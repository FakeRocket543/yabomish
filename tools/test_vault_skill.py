#!/usr/bin/env python3
"""Lint skills/yabomish-vault/SKILL.md against the issue #108 skill contract.

Static contract tests only: they check frontmatter, trigger/install docs and
required agent instructions. They do not call Yabomish MCP or Docker.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILL_DIR = ROOT / "skills/yabomish-vault"
SKILL_PATH = SKILL_DIR / "SKILL.md"
README_PATH = SKILL_DIR / "README.md"

NAME_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
TRIGGERS = (",,vault", ",,report", ",,notion")
CHART_CMD_RE = re.compile(
    r"docker run --rm .*--user .* -v <vault>:/vault:rw yabomish/tools python chart\.py"
)
PYTHON_CMD_RE = re.compile(r"\bpython3?\s+\S*\.py\b")


def parse_frontmatter(text: str) -> tuple[dict[str, str], str]:
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise AssertionError("SKILL.md 第一行必須是 frontmatter 的 ---")
    end = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end = i
            break
    if end is None:
        raise AssertionError("frontmatter 缺少結尾的 ---")
    fields: dict[str, str] = {}
    for line in lines[1:end]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if ":" not in line:
            raise AssertionError(f"frontmatter 行格式錯誤：{line!r}")
        key, value = line.split(":", 1)
        fields[key.strip()] = value.strip()
    return fields, "\n".join(lines[end + 1 :])


def fenced_code_blocks(text: str) -> list[str]:
    return re.findall(r"```[^\n]*\n(.*?)```", text, flags=re.DOTALL)


class VaultSkillContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.skill_text = SKILL_PATH.read_text(encoding="utf-8")
        cls.frontmatter, cls.body = parse_frontmatter(cls.skill_text)
        cls.readme_text = README_PATH.read_text(encoding="utf-8")

    def assert_body_matches(self, pattern: str, label: str):
        self.assertRegex(
            self.body,
            pattern,
            f"SKILL.md 缺少必要指示：{label}",
        )

    # --- frontmatter lint ---

    def test_name_format_length_and_folder_match(self):
        name = self.frontmatter.get("name", "")
        self.assertTrue(name, "frontmatter 缺少 name")
        self.assertTrue(1 <= len(name) <= 64, f"name 長度需 1-64：{len(name)}")
        self.assertRegex(name, NAME_RE, f"name 需小寫加 hyphen：{name!r}")
        self.assertEqual(name, SKILL_DIR.name, "frontmatter name 必須與資料夾同名")
        self.assertEqual(name, "yabomish-vault")

    def test_description_length_and_triggers(self):
        description = self.frontmatter.get("description", "")
        self.assertTrue(1 <= len(description) <= 1024,
                        f"description 長度需 1-1024：{len(description)}")
        for trigger in TRIGGERS:
            self.assertIn(trigger, description, f"description 缺少觸發詞 {trigger}")
        for topic in ("選取文字", "vault", "報告", "圖表", "本地 MCP"):
            self.assertIn(topic, description, f"description 缺少用途說明：{topic}")
        self.assertIn("00-inbox/", description, "description 應說明寫入 inbox")
        self.assertIn("Docker", description, "description 應說明以 Docker 畫圖")

    # --- instruction body rules ---

    def test_body_is_traditional_chinese_agent_instruction(self):
        self.assertRegex(self.body, r"[\u4e00-\u9fff]", "body 需為中文指示")
        self.assert_body_matches(r"##\s*硬性規則", "硬性規則段落")
        self.assert_body_matches(r"##\s*工作流程", "工作流程段落")

    def test_always_get_selection_and_get_context_first(self):
        self.assert_body_matches(
            r"永遠先呼叫\s*`get_selection`\s*與\s*`get_context`",
            "先呼叫 get_selection 與 get_context",
        )
        self.assert_body_matches(r"不要猜測", "不要猜測使用者在看什麼")
        workflow = self.body.split("## 工作流程", 1)[1]
        sel = workflow.index("`get_selection`")
        ctx = workflow.index("`get_context`")
        search = workflow.index("`search_vault`")
        write = workflow.index("`append_inbox`")
        self.assertLess(sel, ctx, "工作流程需先 get_selection 再 get_context")
        self.assertLess(ctx, search, "工作流程需在搜尋前取得 context")
        self.assertLess(search, write, "工作流程需先 search_vault 再 append_inbox")

    def test_always_search_vault_before_writing(self):
        self.assert_body_matches(
            r"寫入任何內容之前，永遠先呼叫\s*`search_vault`",
            "寫入前先 search_vault",
        )
        self.assert_body_matches(r"不要憑空編造連結", "禁止編造連結")
        self.assert_body_matches(r"實際在 vault 找到的 note", "只連到實際找到的 note")

    def test_draft_only_in_inbox_with_status_frontmatter(self):
        self.assert_body_matches(r"只寫到\s*`00-inbox/`", "只寫到 00-inbox/")
        self.assert_body_matches(r"status:\s*draft", "frontmatter status: draft")
        self.assert_body_matches(r"不要直接建立或修改正式 note", "不直接寫正式 note")
        self.assertIn("append_inbox", self.body, "需使用 append_inbox 寫入 draft")
        self.assertRegex(self.body, r"review", "需等待使用者 review")
        self.assertNotRegex(
            self.body,
            r"(?:直接|可以)\s*(?:寫入|修改)\s*正式\s*note",
            "不得指示直接寫正式 note",
        )

    def test_link_style_and_obsidian_directory(self):
        self.assertIn("`[[Note]]`", self.body, "內部連結需用 [[Note]]")
        self.assertIn("`[text](url)`", self.body, "外部連結需用 [text](url)")
        self.assert_body_matches(r"絕不碰\s*`\.obsidian/`", "不得碰 .obsidian/")

    def test_charts_use_docker_and_attachments(self):
        self.assertRegex(
            self.body,
            CHART_CMD_RE,
            "圖表命令需為 docker run --rm ... -v <vault>:/vault:rw yabomish/tools python chart.py",
        )
        for flag in (
            "timeout 60s",
            "--read-only",
            "--tmpfs /tmp",
            "--cap-drop ALL",
            "--security-opt no-new-privileges",
            "--network none",
            "--memory 512m",
            "--cpus 1",
            "--pids-limit 128",
            "--user",
        ):
            self.assertIn(flag, self.body, f"圖表命令缺少必要硬化參數：{flag}")
        self.assertIn("`attachments/`", self.body, "圖需存到 attachments/")
        self.assertIn("`![[chart.png]]`", self.body, "md 需用 ![[chart.png]] 引用")
        self.assert_body_matches(r"不要在 host 跑 Python", "禁止在 host 跑 Python")
        self.assert_body_matches(
            r"不要改用 host Python 當 fallback",
            "Docker 不可用時不得 fallback 到 host Python",
        )

    def test_no_host_python_chart_invocation(self):
        for block in fenced_code_blocks(self.body):
            for line in block.splitlines():
                if PYTHON_CMD_RE.search(line):
                    self.assertIn(
                        "docker run",
                        line,
                        f"code block 不得在 host 直接跑 Python：{line!r}",
                    )
        for line in self.body.splitlines():
            if PYTHON_CMD_RE.search(line) and "python chart.py" in line:
                self.assertIn(
                    "docker run",
                    line,
                    f"圖表指令必須包在 docker run：{line!r}",
                )
        self.assertNotRegex(
            self.body,
            r"(?:可以|請|直接)\s*(?:在\s*host|用\s*host|在主機)\s*(?:跑|執行)\s*Python",
            "不得指示在主機執行 Python",
        )

    def test_final_reply_only_summary_and_paths(self):
        self.assert_body_matches(
            r"只回傳精簡摘要與檔案路徑給輸入法",
            "只回摘要與路徑給輸入法",
        )
        self.assert_body_matches(
            r"不要把整份報告貼回候選窗",
            "不得把整份報告塞回輸入法",
        )

    def test_mcp_unreachable_guidance(self):
        section = self.body.split("## 連不到本地 MCP 時", 1)
        self.assertEqual(len(section), 2, "需有「連不到本地 MCP 時」段落")
        text = section[1]
        self.assertRegex(text, r"tunnel", "需提示 tunnel")
        self.assertRegex(text, r"本地\s*CLI", "需提示改用本地 CLI")
        self.assertRegex(text, r"不要猜測", "不得猜測選取內容")
        self.assertRegex(text, r"不要假裝已寫入|不要無聲失敗|不要默默失敗", "不得靜默失敗")
        self.assertRegex(text, r"雲端\s*agent", "需說明雲端 agent 情境")

    def test_workflow_covers_append_inbox_and_review(self):
        workflow = self.body.split("## 工作流程", 1)[1]
        for token in ("get_selection", "get_context", "search_vault",
                      "append_inbox", "review"):
            self.assertIn(token, workflow, f"工作流程缺少 {token}")
        self.assertIn("摘要與檔案路徑", workflow, "工作流程需回摘要與路徑")

    # --- install / usage / version docs ---

    def test_install_and_update_steps(self):
        docs = self.skill_text + "\n" + self.readme_text
        self.assertIn("npx skills add yabomish/vault", docs)
        self.assertIn("/install yabomish-vault", docs)
        self.assertIn("git pull", docs)
        self.assertIn("fork", docs.lower(), "需說明可 fork")
        self.assertRegex(self.skill_text, r"純文字", "需說明 skill 為純文字")
        self.assertRegex(docs, r"不需要重裝", "需說明更新不用重裝 App")
        self.assertRegex(docs, r"版本相容性|相容性", "需註記版本相容性")
        self.assertIn("yabomish/tools", docs, "需註記 yabomish/tools image")
        self.assertIn("三步驟", self.readme_text, "README 需列安裝三步驟")
        readme_steps = self.readme_text.split("## 安裝三步驟", 1)[1]
        steps = readme_steps.split("## ", 1)[0]
        self.assertRegex(steps, r"(?s)1\. .*2\. .*3\.", "安裝三步驟需編號 1-3")

    def test_trigger_phrases_documented(self):
        for trigger in TRIGGERS:
            self.assertIn(trigger, self.body, f"SKILL.md 缺少觸發詞 {trigger}")
            self.assertIn(trigger, self.readme_text, f"README 缺少觸發詞 {trigger}")
        for topic in ("選取文字", "深入報告", "圖表"):
            self.assertIn(topic, self.readme_text, f"README 缺少用途 {topic}")
        self.assertRegex(self.body, r"選取文字.*vault|選取文字寫進 vault", "選取文字用途")
        self.assertRegex(self.body, r"深入報告", "深入報告用途")
        self.assertRegex(self.body, r"圖表", "圖表用途")

    def test_no_untested_agent_support_claims(self):
        docs = self.skill_text + "\n" + self.readme_text
        self.assertIn("未逐一驗證", docs, "需聲明未逐一驗證 agent／版本")
        self.assertRegex(docs, r"不宣稱特定 agent|不代表已支援", "不得宣稱未驗證 agent")
        self.assertNotIn("已驗證", docs, "不得聲稱已驗證")
        for agent in ("Claude Code", "Codex", "Gemini CLI"):
            self.assertNotIn(agent, docs, f"不得宣稱支援未驗證的 {agent}")

    def test_readme_files_and_test_command(self):
        self.assertIn("tools/test_vault_skill.py", self.readme_text)
        self.assertIn("skills/yabomish-vault/SKILL.md", self.readme_text)
        self.assertIn("00-inbox/", self.readme_text)
        self.assertIn("status: draft", self.readme_text)
        self.assertIn("docker run --rm ... -v <vault>:/vault:rw yabomish/tools python chart.py",
                      self.readme_text)
        for flag in ("--read-only", "--network none", "--cap-drop ALL", "--user", "timeout"):
            self.assertIn(flag, self.readme_text, f"README 圖表說明缺少硬化參數：{flag}")


if __name__ == "__main__":
    unittest.main()
