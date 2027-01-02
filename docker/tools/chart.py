#!/usr/bin/env python3
"""Safe chart renderer for Yabomish vault attachments (issue #109).

Reads an allowlisted chart type plus a JSON data object and writes a PNG or
SVG file strictly under /vault/attachments/. There is no eval, no shell and
no arbitrary matplotlib code: chart types, options and data shapes are
validated up front, and matplotlib is imported lazily so CLI validation and
--help work without matplotlib installed.

Success prints one JSON object to stdout:
    {"ok": true, "output": "/vault/attachments/chart.png", "format": "png",
     "chart_type": "bar", "bytes": 12345}
Errors print one JSON object to stderr and exit non-zero:
    {"ok": false, "error": {"code": "invalid_output_path", "message": "..."}}
Exit codes: 2 validation error, 3 missing runtime dependency, 1 render/write.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import os
import sys
import tempfile
from pathlib import Path

VAULT_ROOT = Path("/vault")
ATTACHMENTS_ROOT = Path("/vault/attachments")

CHART_TYPES = ("bar", "line", "pie", "scatter", "histogram")
THEMES = ("light", "dark")
OUTPUT_SUFFIXES = (".png", ".svg")

MAX_JSON_BYTES = 1024 * 1024
MAX_CSV_BYTES = 1024 * 1024
MAX_SERIES = 12
MAX_POINTS = 5000
MAX_LABELS = 100
MAX_TEXT_LEN = 200
MAX_BINS = 100
MIN_WIDTH, MAX_WIDTH = 2.0, 30.0
MIN_HEIGHT, MAX_HEIGHT = 1.0, 30.0
MIN_DPI, MAX_DPI = 72, 600
MAX_PIXELS = 16_000_000

EXIT_RENDER = 1
EXIT_VALIDATION = 2
EXIT_MISSING_DEP = 3

PALETTE = (
    "#4e79a7",
    "#f28e2b",
    "#e15759",
    "#76b7b2",
    "#59a14f",
    "#edc948",
    "#b07aa1",
    "#ff9da7",
    "#9c755f",
    "#bab0ac",
    "#2f7ed8",
    "#8d6e63",
)


class ChartError(Exception):
    """Structured, user-facing failure."""

    def __init__(self, code: str, message: str, exit_code: int = EXIT_VALIDATION):
        super().__init__(message)
        self.code = code
        self.message = message
        self.exit_code = exit_code


class JsonArgumentParser(argparse.ArgumentParser):
    """ArgumentParser that reports errors as structured ChartError."""

    def error(self, message: str):  # type: ignore[override]
        raise ChartError("invalid_arguments", message, EXIT_VALIDATION)


def _is_within(path: Path, root: Path) -> bool:
    try:
        path.relative_to(root)
    except ValueError:
        return False
    return True


def validate_output_path(raw: str, root: Path = ATTACHMENTS_ROOT) -> Path:
    """Return the resolved output path if it is a PNG/SVG under ``root``.

    Relative paths resolve below ``root.parent`` (normally /vault). Path
    traversal, sibling-prefix tricks, missing/odd extensions, directory
    targets and symlink escapes (realpath leaves ``root``) are rejected.
    """
    if not isinstance(raw, str) or not raw.strip():
        raise ChartError("invalid_output_path", "--output must be a non-empty path")
    if "\x00" in raw:
        raise ChartError("invalid_output_path", "output path contains a NUL byte")

    root_dir = Path(root)
    if root_dir.is_symlink():
        raise ChartError("invalid_output_path", "attachments directory must not be a symlink")
    vault_dir = root_dir.parent
    if vault_dir.is_symlink():
        raise ChartError("invalid_output_path", "vault directory must not be a symlink")
    resolved_vault = Path(os.path.realpath(vault_dir))
    resolved_root = Path(os.path.realpath(root_dir))
    if not _is_within(resolved_root, resolved_vault) or resolved_root == resolved_vault:
        raise ChartError("invalid_output_path", "attachments directory escapes the vault root")
    candidate = Path(raw)
    if not candidate.is_absolute():
        candidate = root_dir.parent / candidate
    resolved = Path(os.path.realpath(candidate))

    if not _is_within(resolved, resolved_root) or resolved == resolved_root:
        raise ChartError(
            "invalid_output_path",
            f"output must be a file under {resolved_root}/ (got {raw!r})",
        )
    if resolved.is_dir():
        raise ChartError("invalid_output_path", "output path is a directory")
    if resolved.suffix.lower() not in OUTPUT_SUFFIXES:
        raise ChartError(
            "invalid_output_path",
            f"output extension must be one of {', '.join(OUTPUT_SUFFIXES)} (got {raw!r})",
        )
    # A path whose parent has a non-directory component cannot be written.
    if resolved.parent.exists() and not resolved.parent.is_dir():
        raise ChartError("invalid_output_path", "output parent is not a directory")
    return resolved


def validate_input_path(raw: str, vault_root: Path = VAULT_ROOT) -> Path:
    """Return a CSV file resolved strictly under ``vault_root`` (/vault)."""
    if not isinstance(raw, str) or not raw.strip():
        raise ChartError("invalid_input_path", "--input must be a non-empty path")
    if "\x00" in raw:
        raise ChartError("invalid_input_path", "input path contains a NUL byte")

    root_dir = Path(vault_root)
    resolved_root = Path(os.path.realpath(root_dir))
    candidate = Path(raw)
    if not candidate.is_absolute():
        candidate = root_dir / candidate
    resolved = Path(os.path.realpath(candidate))

    if not _is_within(resolved, resolved_root) or resolved == resolved_root:
        raise ChartError(
            "invalid_input_path",
            f"input must be a CSV file under {resolved_root}/ (got {raw!r})",
        )
    if resolved.suffix.lower() != ".csv":
        raise ChartError("invalid_input_path", f"input must end in .csv (got {raw!r})")
    if not resolved.is_file():
        raise ChartError("invalid_input_path", f"input CSV does not exist: {raw!r}")
    return resolved


def _reject_json_constant(token: str):
    raise ChartError("invalid_data", f"non-finite JSON number is not allowed: {token}")


def load_data_json(raw: str) -> dict:
    """Parse the --data JSON string (or stdin when ``raw`` is ``-``)."""
    if not isinstance(raw, str) or not raw.strip():
        raise ChartError("invalid_data", "--data must be a JSON object")
    if raw == "-":
        raw = sys.stdin.read(MAX_JSON_BYTES + 1)
    if len(raw.encode("utf-8", "replace")) > MAX_JSON_BYTES:
        raise ChartError("invalid_data", "data JSON exceeds 1 MiB limit")
    try:
        parsed = json.loads(raw, parse_constant=_reject_json_constant)
    except ChartError:
        raise
    except (json.JSONDecodeError, ValueError) as exc:
        raise ChartError("invalid_data", f"data is not valid JSON: {exc}") from exc
    if not isinstance(parsed, dict):
        raise ChartError("invalid_data", "data must be a JSON object")
    return parsed


def _csv_number(cell: str, field: str) -> float:
    text = cell.strip()
    if not text:
        raise ChartError("invalid_data", f"{field} is empty")
    try:
        value = float(text)
    except ValueError as exc:
        raise ChartError("invalid_data", f"{field} must be a number") from exc
    if not math.isfinite(value) or abs(value) > 1e15:
        raise ChartError("invalid_data", f"{field} must be a finite in-range number")
    return value


def load_csv_data(path: Path) -> dict:
    """Parse a limited UTF-8 CSV table: label column + 1..MAX_SERIES number columns."""
    try:
        with path.open("rb") as handle:
            raw_bytes = handle.read(MAX_CSV_BYTES + 1)
    except OSError as exc:
        raise ChartError("invalid_data", f"cannot read input CSV: {exc}") from exc
    if len(raw_bytes) > MAX_CSV_BYTES:
        raise ChartError("invalid_data", "input CSV exceeds 1 MiB limit")
    try:
        text = raw_bytes.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ChartError("invalid_data", "input CSV must be UTF-8") from exc

    try:
        rows = [
            row
            for row in csv.reader(text.splitlines())
            if row and any(cell.strip() for cell in row)
        ]
    except csv.Error as exc:
        raise ChartError("invalid_data", f"invalid CSV: {exc}") from exc
    if len(rows) < 2:
        raise ChartError("invalid_data", "CSV needs a header row and at least one data row")
    header = rows[0]
    if len(header) < 2:
        raise ChartError(
            "invalid_data", "CSV needs a label column and at least one numeric column"
        )
    if len(header) - 1 > MAX_SERIES:
        raise ChartError("invalid_data", f"CSV supports at most {MAX_SERIES} value columns")
    names = [
        _text(header[i], f"CSV header[{i}]") for i in range(1, len(header))
    ]
    data_rows = rows[1:]
    if len(data_rows) > MAX_LABELS:
        raise ChartError("invalid_data", f"CSV supports at most {MAX_LABELS} data rows")

    labels = []
    columns: list[list[float]] = [[] for _ in names]
    for row_index, row in enumerate(data_rows, start=2):
        if len(row) != len(header):
            raise ChartError(
                "invalid_data",
                f"CSV row {row_index} has {len(row)} columns, expected {len(header)}",
            )
        labels.append(
            _text(row[0], f"CSV row {row_index} label", allow_empty=True)
        )
        for col_index in range(1, len(header)):
            columns[col_index - 1].append(
                _csv_number(row[col_index], f"CSV row {row_index} column {col_index + 1}")
            )

    return {
        "labels": labels,
        "series": [
            {"name": names[i], "values": columns[i]} for i in range(len(names))
        ],
    }


def _text(value, field: str, *, allow_empty: bool = False, default: str | None = None) -> str:
    if value is None:
        if default is not None:
            return default
        raise ChartError("invalid_data", f"{field} is required")
    if not isinstance(value, str):
        raise ChartError("invalid_data", f"{field} must be a string")
    if any(ord(ch) < 32 and ch not in "\n\t" for ch in value):
        raise ChartError("invalid_data", f"{field} contains control characters")
    value = value.strip()
    if not value and not allow_empty:
        raise ChartError("invalid_data", f"{field} must not be empty")
    if len(value) > MAX_TEXT_LEN:
        raise ChartError("invalid_data", f"{field} exceeds {MAX_TEXT_LEN} characters")
    return value


def _labels(raw, *, required: bool) -> list[str] | None:
    if raw is None:
        if required:
            raise ChartError("invalid_data", "labels is required")
        return None
    if not isinstance(raw, list) or not 1 <= len(raw) <= MAX_LABELS:
        raise ChartError("invalid_data", f"labels must be a list of 1..{MAX_LABELS} strings")
    return [_text(item, f"labels[{i}]", allow_empty=True) for i, item in enumerate(raw)]


def _number(value, field: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ChartError("invalid_data", f"{field} must be a number")
    number = float(value)
    if not math.isfinite(number):
        raise ChartError("invalid_data", f"{field} must be finite")
    if abs(number) > 1e15:
        raise ChartError("invalid_data", f"{field} is out of range")
    return number


def _number_list(raw, field: str) -> list[float]:
    if not isinstance(raw, list) or not 1 <= len(raw) <= MAX_POINTS:
        raise ChartError(
            "invalid_data", f"{field} must be a list of 1..{MAX_POINTS} numbers"
        )
    return [_number(item, f"{field}[{i}]") for i, item in enumerate(raw)]


def _points(raw, field: str) -> list[list[float]]:
    if not isinstance(raw, list) or not 1 <= len(raw) <= MAX_POINTS:
        raise ChartError(
            "invalid_data", f"{field} must be a list of 1..{MAX_POINTS} [x, y] pairs"
        )
    points = []
    for i, item in enumerate(raw):
        if not isinstance(item, (list, tuple)) or len(item) != 2:
            raise ChartError("invalid_data", f"{field}[{i}] must be an [x, y] pair")
        points.append(
            [
                _number(item[0], f"{field}[{i}][0]"),
                _number(item[1], f"{field}[{i}][1]"),
            ]
        )
    return points


def parse_chart_data(chart_type: str, obj) -> dict:
    """Validate and normalize the JSON data for an allowlisted chart type."""
    if chart_type not in CHART_TYPES:
        raise ChartError(
            "invalid_chart_type",
            f"chart type must be one of {', '.join(CHART_TYPES)} (got {chart_type!r})",
        )
    if not isinstance(obj, dict):
        raise ChartError("invalid_data", "data must be a JSON object")

    if chart_type in ("bar", "line"):
        labels = _labels(obj.get("labels"), required=False)
        raw_series = obj.get("series")
        if raw_series is not None:
            if not isinstance(raw_series, list) or not 1 <= len(raw_series) <= MAX_SERIES:
                raise ChartError(
                    "invalid_data", f"series must be a list of 1..{MAX_SERIES} objects"
                )
            series = []
            length = len(labels) if labels is not None else None
            for i, item in enumerate(raw_series):
                if not isinstance(item, dict):
                    raise ChartError("invalid_data", f"series[{i}] must be an object")
                name = _text(
                    item.get("name"),
                    f"series[{i}].name",
                    default=f"Series {i + 1}",
                )
                values = _number_list(item.get("values"), f"series[{i}].values")
                if length is None:
                    length = len(values)
                elif len(values) != length:
                    raise ChartError(
                        "invalid_data", f"series[{i}].values length does not match labels"
                    )
                series.append({"name": name, "values": values})
            if labels is not None and len(labels) != length:
                raise ChartError("invalid_data", "labels length does not match values")
        else:
            values = _number_list(obj.get("values"), "values")
            if labels is not None and len(labels) != len(values):
                raise ChartError("invalid_data", "labels length does not match values")
            series = [{"name": "", "values": values}]
        return {"labels": labels, "series": series}

    if chart_type == "pie":
        labels = _labels(obj.get("labels"), required=True)
        values = _number_list(obj.get("values"), "values")
        if labels is None or len(labels) != len(values):
            raise ChartError("invalid_data", "labels length does not match values")
        if any(value < 0 for value in values):
            raise ChartError("invalid_data", "pie values must be non-negative")
        if sum(values) <= 0:
            raise ChartError("invalid_data", "pie values must sum to a positive number")
        return {"labels": labels, "values": values}

    if chart_type == "scatter":
        raw_series = obj.get("series")
        if raw_series is not None:
            if not isinstance(raw_series, list) or not 1 <= len(raw_series) <= MAX_SERIES:
                raise ChartError(
                    "invalid_data", f"series must be a list of 1..{MAX_SERIES} objects"
                )
            series = []
            for i, item in enumerate(raw_series):
                if not isinstance(item, dict):
                    raise ChartError("invalid_data", f"series[{i}] must be an object")
                name = _text(
                    item.get("name"),
                    f"series[{i}].name",
                    default=f"Series {i + 1}",
                )
                points = _points(item.get("points"), f"series[{i}].points")
                series.append({"name": name, "points": points})
            return {"series": series}
        points = _points(obj.get("points"), "points")
        return {"series": [{"name": "", "points": points}]}

    # histogram
    values = _number_list(obj.get("values"), "values")
    bins = obj.get("bins")
    if bins is not None:
        if isinstance(bins, bool) or not isinstance(bins, int) or not 1 <= bins <= MAX_BINS:
            raise ChartError("invalid_data", f"bins must be an integer 1..{MAX_BINS}")
    return {"values": values, "bins": bins}


def _import_pyplot():
    try:
        import matplotlib

        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except Exception as exc:  # noqa: BLE001 - missing/broken optional backend
        raise ChartError(
            "matplotlib_unavailable",
            f"matplotlib could not be imported: {exc}",
            EXIT_MISSING_DEP,
        ) from exc
    matplotlib.rcParams["font.sans-serif"] = [
        "Noto Sans CJK TC",
        "Noto Sans CJK SC",
        "DejaVu Sans",
    ]
    matplotlib.rcParams["axes.unicode_minus"] = False
    return plt


def _palette(index: int) -> str:
    return PALETTE[index % len(PALETTE)]


def render_chart(plt, chart_type: str, data: dict, options: dict):
    """Render one allowlisted chart and return the matplotlib figure."""
    dark = options["theme"] == "dark"
    bg = "#1f1f1f" if dark else "#ffffff"
    axes_bg = "#2b2b2b" if dark else "#ffffff"
    fg = "#f2f2f2" if dark else "#1a1a1a"
    grid = "#555555" if dark else "#dddddd"

    fig, ax = plt.subplots(
        figsize=(options["width"], options["height"]),
        dpi=options["dpi"],
    )
    fig.patch.set_facecolor(bg)
    if chart_type != "pie":
        ax.set_facecolor(axes_bg)
        ax.tick_params(colors=fg)
        for spine in ax.spines.values():
            spine.set_color(grid)
        ax.grid(True, axis="y" if chart_type != "scatter" else "both", color=grid, alpha=0.6)
        ax.set_axisbelow(True)
    else:
        ax.set_facecolor(bg)

    title = options["title"]
    if title:
        ax.set_title(title, color=fg)
    if chart_type != "pie":
        if options["x_label"]:
            ax.set_xlabel(options["x_label"], color=fg)
        if options["y_label"]:
            ax.set_ylabel(options["y_label"], color=fg)

    legend_needed = False
    if chart_type == "bar":
        labels = data["labels"]
        series = data["series"]
        count = len(series[0]["values"])
        x_values = list(range(count))
        width = 0.8 / len(series)
        for i, item in enumerate(series):
            values = item["values"]
            offsets = [x + (i - (len(series) - 1) / 2) * width for x in x_values]
            ax.bar(
                offsets,
                values,
                width=width,
                color=_palette(i),
                label=item["name"] or None,
            )
            if item["name"]:
                legend_needed = True
        if labels is not None:
            ax.set_xticks(x_values)
            rotation = 30 if len(labels) > 8 else 0
            ax.set_xticklabels(
                labels,
                rotation=rotation,
                ha="right" if rotation else "center",
                color=fg,
            )
        if legend_needed:
            ax.legend(facecolor=axes_bg, edgecolor=grid, labelcolor=fg)

    elif chart_type == "line":
        labels = data["labels"]
        series = data["series"]
        count = len(series[0]["values"])
        x_values = list(range(count))
        marker = "o" if count <= 40 else None
        for i, item in enumerate(series):
            ax.plot(
                x_values,
                item["values"],
                color=_palette(i),
                marker=marker,
                linewidth=2,
                label=item["name"] or None,
            )
            if item["name"]:
                legend_needed = True
        if labels is not None:
            tick_step = max(1, math.ceil(len(labels) / 12))
            tick_positions = list(range(0, len(labels), tick_step))
            ax.set_xticks(tick_positions)
            ax.set_xticklabels(
                [labels[i] for i in tick_positions],
                rotation=30 if len(tick_positions) > 8 else 0,
                ha="right" if len(tick_positions) > 8 else "center",
                color=fg,
            )
        if legend_needed:
            ax.legend(facecolor=axes_bg, edgecolor=grid, labelcolor=fg)

    elif chart_type == "pie":
        labels = data["labels"]
        values = data["values"]
        pie_result = ax.pie(
            values,
            labels=labels if len(labels) <= 20 else None,
            colors=[_palette(i) for i in range(len(values))],
            autopct="%1.1f%%" if len(values) <= 20 else None,
            textprops={"color": fg},
            wedgeprops={"edgecolor": bg, "linewidth": 1},
        )
        wedges = pie_result[0]
        if len(labels) > 20:
            ax.legend(
                wedges,
                labels,
                loc="center left",
                bbox_to_anchor=(1, 0.5),
                facecolor=bg,
                edgecolor=grid,
                labelcolor=fg,
            )
        ax.set_aspect("equal")

    elif chart_type == "scatter":
        for i, item in enumerate(data["series"]):
            xs = [point[0] for point in item["points"]]
            ys = [point[1] for point in item["points"]]
            ax.scatter(
                xs,
                ys,
                s=24,
                alpha=0.85,
                color=_palette(i),
                label=item["name"] or None,
            )
            if item["name"]:
                legend_needed = True
        if legend_needed:
            ax.legend(facecolor=axes_bg, edgecolor=grid, labelcolor=fg)

    else:  # histogram
        bins = data["bins"] if data["bins"] is not None else 30
        ax.hist(
            data["values"],
            bins=bins,
            color=_palette(0),
            edgecolor=axes_bg,
        )

    fig.tight_layout()
    return fig


def _write_figure(plt, fig, resolved: Path, root: Path) -> tuple[int, Path]:
    """Save figure atomically to a temp file and replace ``resolved``."""
    parent = resolved.parent
    try:
        parent.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        raise ChartError(
            "output_write_failed",
            f"cannot create output directory: {exc}",
            EXIT_RENDER,
        ) from exc

    # Re-validate after creating directories / before writing to catch symlink
    # changes and keep the final path under /vault/attachments/.
    final = validate_output_path(str(resolved), root)
    fmt = final.suffix.lower().lstrip(".")
    temp_path = None
    try:
        fd, temp_path = tempfile.mkstemp(
            prefix=".chart-", suffix=final.suffix.lower(), dir=str(final.parent)
        )
        os.close(fd)
        fig.savefig(temp_path, format=fmt, bbox_inches="tight", facecolor=fig.get_facecolor())
        os.chmod(temp_path, 0o644)
        os.replace(temp_path, final)
        temp_path = None
        return os.path.getsize(final), final
    except ChartError:
        raise
    except OSError as exc:
        raise ChartError(
            "output_write_failed", f"cannot write chart: {exc}", EXIT_RENDER
        ) from exc
    finally:
        plt.close(fig)
        if temp_path is not None:
            try:
                os.unlink(temp_path)
            except OSError:
                pass


def build_parser() -> JsonArgumentParser:
    parser = JsonArgumentParser(
        prog="chart.py",
        description=(
            "Render an allowlisted chart to PNG or SVG under /vault/attachments/. "
            "Data is JSON passed with --data; no code is evaluated."
        ),
    )
    parser.add_argument(
        "--type",
        default="bar",
        choices=CHART_TYPES,
        help="chart type (default: bar): " + ", ".join(CHART_TYPES),
    )
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument(
        "--data",
        help="JSON data object (or '-' to read JSON from stdin); max 1 MiB",
    )
    source.add_argument(
        "--input",
        help="CSV table under /vault/ (label column + numeric columns); max 1 MiB",
    )
    parser.add_argument(
        "--output",
        required=True,
        help="output file under /vault/attachments/ ending in .png or .svg",
    )
    parser.add_argument("--title", default=None, help="chart title (<= 200 chars)")
    parser.add_argument("--x-label", default=None, help="x-axis label (<= 200 chars)")
    parser.add_argument("--y-label", default=None, help="y-axis label (<= 200 chars)")
    parser.add_argument(
        "--width", type=float, default=8.0, help="figure width in inches (2..30)"
    )
    parser.add_argument(
        "--height", type=float, default=4.5, help="figure height in inches (1..30)"
    )
    parser.add_argument("--dpi", type=int, default=150, help="PNG DPI (72..600)")
    parser.add_argument(
        "--theme", choices=THEMES, default="light", help="color theme (default: light)"
    )
    return parser


def _validate_options(args) -> dict:
    if not math.isfinite(args.width) or not MIN_WIDTH <= args.width <= MAX_WIDTH:
        raise ChartError(
            "invalid_option", f"--width must be between {MIN_WIDTH} and {MAX_WIDTH}"
        )
    if not math.isfinite(args.height) or not MIN_HEIGHT <= args.height <= MAX_HEIGHT:
        raise ChartError(
            "invalid_option", f"--height must be between {MIN_HEIGHT} and {MAX_HEIGHT}"
        )
    if not MIN_DPI <= args.dpi <= MAX_DPI:
        raise ChartError("invalid_option", f"--dpi must be between {MIN_DPI} and {MAX_DPI}")
    if args.width * args.height * args.dpi * args.dpi > MAX_PIXELS:
        raise ChartError(
            "invalid_option",
            f"width*height*dpi^2 must not exceed {MAX_PIXELS} pixels",
        )
    return {
        "title": _text(args.title, "--title", allow_empty=True) if args.title is not None else "",
        "x_label": (
            _text(args.x_label, "--x-label", allow_empty=True)
            if args.x_label is not None
            else ""
        ),
        "y_label": (
            _text(args.y_label, "--y-label", allow_empty=True)
            if args.y_label is not None
            else ""
        ),
        "width": args.width,
        "height": args.height,
        "dpi": args.dpi,
        "theme": args.theme,
    }


def _fail(code: str, message: str, exit_code: int) -> int:
    payload = {"ok": False, "error": {"code": code, "message": message}}
    print(json.dumps(payload, ensure_ascii=False), file=sys.stderr)
    return exit_code


def main(argv=None) -> int:
    try:
        args = build_parser().parse_args(argv)
        if args.type not in CHART_TYPES:
            raise ChartError("invalid_chart_type", f"unsupported chart type: {args.type!r}")
        resolved = validate_output_path(args.output)
        options = _validate_options(args)
        if args.input is not None:
            input_path = validate_input_path(args.input)
            if args.type in ("scatter", "histogram"):
                raise ChartError(
                    "invalid_data",
                    f"--input CSV is not supported for {args.type}; use --data JSON",
                )
            csv_data = load_csv_data(input_path)
            if args.type == "pie":
                if len(csv_data["series"]) != 1:
                    raise ChartError(
                        "invalid_data", "pie --input needs exactly one value column"
                    )
                data_obj = {
                    "labels": csv_data["labels"],
                    "values": csv_data["series"][0]["values"],
                }
            else:
                data_obj = csv_data
        else:
            data_obj = load_data_json(args.data)
        data = parse_chart_data(args.type, data_obj)
        plt = _import_pyplot()
        fig = render_chart(plt, args.type, data, options)
        written, final = _write_figure(plt, fig, resolved, ATTACHMENTS_ROOT)
        payload = {
            "ok": True,
            "output": str(final),
            "format": final.suffix.lower().lstrip("."),
            "chart_type": args.type,
            "bytes": written,
        }
        print(json.dumps(payload, ensure_ascii=False))
        return 0
    except ChartError as exc:
        return _fail(exc.code, exc.message, exc.exit_code)
    except SystemExit:
        raise
    except Exception as exc:  # noqa: BLE001 - never leak a traceback as output
        return _fail("render_failed", f"{type(exc).__name__}: {exc}", EXIT_RENDER)


if __name__ == "__main__":
    sys.exit(main())
