# 音效素材出處與授權

Yabomish 的可選回饋音效（打字機與錯誤提示）全部源自 **CC0 1.0（公眾領域）** 錄音，
打包為 AAC-LC、44.1 kHz、單聲道、96 kbps 的 `.m4a`，位於
`YabomishIM/Resources/Sounds/`（IM 與偏好設定 App 各複製一份到 `Contents/Resources/Sounds/`）。
CC0 不要求署名；以下保留來源與處理紀錄，方便再散布與替換素材。

## 素材表

| 檔案 | 用途 | 原始錄音 | 作者 | 授權 | 處理 |
|---|---|---|---|---|---|
| `key-01.m4a` … `key-08.m4a` | 字母／數字（8 個固定取樣，依 keyCode 固定對應） | [Typewriter #5（Hermes Precisa 305）](https://bigsoundbank.com/typewriter-5-s2838.html) | Joseph SARDIN / BigSoundBank | CC0 1.0 | SoundType `BigSoundBank-HermesPrecisa305` 切出的單鍵片段；Yabomish 峰值歸一至 -6 dBFS、轉 AAC |
| `punctuation.m4a` | 標點／符號鍵 | [Typewriter #5（Hermes Precisa 305）](https://bigsoundbank.com/typewriter-5-s2838.html) | Joseph SARDIN / BigSoundBank | CC0 1.0 | SoundType `BigSoundBank-HermesPrecisa305` 的 `key-09.wav`；Yabomish 固定升調 300 cents、裁切至 0.11 秒、淡出 15 ms、峰值歸一、轉 AAC |
| `space.m4a` | 空白鍵 | [Typewriter, space（Hermes Precisa 305）](https://bigsoundbank.com/typewriter-space-s2843.html) | Joseph SARDIN / BigSoundBank | CC0 1.0 | 同上（SoundType 片段） |
| `backspace.m4a` | 退格／刪除 | [Typewriter Typing, Bell and Roller（Freesound 801118）](https://freesound.org/people/nvmbky/sounds/801118/) | nvmbky | CC0 1.0 | SoundType `Freesound-CloseVintage` 的 `backspace` 段落；峰值歸一、轉 AAC |
| `return.m4a` | 換行／Enter | [Typewriter Desk（Chosic 54458）](https://www.chosic.com/download-audio/54458/) | Sound Effects / Chosic | CC0 1.0 | SoundType `Chosic-TypewriterDesk` 的 `enter/return.wav`；裁切至 0.18 秒、淡出 15 ms、峰值歸一、轉 AAC |
| `error.m4a` | 需要提醒的失敗提示 | [Error](https://opengameart.org/content/error) | EZduzziteh / OpenGameArt | CC0 1.0 | 裁切至 0.42 秒、淡入 4 ms／淡出 70 ms、峰值歸一、轉 AAC |

SoundType（<https://github.com/M3RCU3Y/SoundType>，MIT）提供的是 CC0 錄音的分段／前處理；
其 MIT 授權全文見 `docs/licenses/SoundType-MIT.txt`。若重新打包，請保留此檔與
`YabomishIM/Resources/Sounds/ATTRIBUTION.md`。

## 來源 WAV 校驗

下載日期 2026-12-30。SoundType pack 內的 WAV（44.1 kHz、16-bit、單聲道）SHA-256：

```
Hermes key-01.wav  56e87d97d7c91069...
Hermes key-09.wav  14fb78b963b0b6d3d8060de6825e13f6bb5b136503827faf403648559f77521a
space.wav          807773e6c3f43748...
backspace.wav      5498321a6b39b800...
Chosic return.wav  ba532ef4f61a69ffae3721d3c39865cb78ebcd734940cb9eecd01ee71d71f805
```

OpenGameArt 原始 `error_0.ogg`（轉 WAV 後）SHA-256：`b69eacfdcf6ee40b46064e740fcfcd88e58226e39c4cc3d3eae5834d29d58477`。

## 產出與可重建性

轉檔指令（以 `ffmpeg` 為例；`sox` 先做峰值歸一／裁切）：

```
sox source.wav -r 44100 -c 1 out.wav gain -n -6
ffmpeg -i out.wav -c:a aac -b:a 96k -movflags +faststart out.m4a
```

`punctuation.m4a` 另以 `sox ... pitch 300 trim 0 0.11 fade 0 0.11 0.015 gain -n -6` 處理；
`return.m4a` 與 `error.m4a` 另先以 `sox ... trim` 與 `fade t` 裁切淡出；輸出為 AAC-LC。
重新產生後，請以 `ffmpeg -i out.m4a` 確認編碼與長度，並執行 `./yabomish.sh test`；
`testSoundAssets` 會實際解碼全部素材並驗證 `SoundEffectPlayer` 預載。

## 產出檔案 SHA-256

```
240e0b8939fa8c21d5fbc75a2a6b132123652c90c29d2a68a6944561a7894398  backspace.m4a
f2788dc4c12a834d5cb738fecd19fa1cf9b8bb2aa40952d73d36e4615dcf579e  error.m4a
c7ff96719d5af7d2a71c6f63318aaf77a4c5ae41a93736e2767d3ea58bb0df05  key-01.m4a
736f7428257f4e88b3029f16ea69b1484be446d4649e7b101dbd992e6e654418  key-02.m4a
88ca5f093629e68a28ec816f992af9519a74786952c2e4e7566c3124e5f94c27  key-03.m4a
e24f46b8cbdf82b2f8707842ab35e879b9119ca3c663c6469efab1d2212d0a3e  key-04.m4a
4e8baf42866b09f9c9d90a05c2a8a69bd9a85daefade4ad192504b76cc5b894f  key-05.m4a
d2fb529ff7764989d9a283b8865b5c7795e01408bef6130693692e68778a5cb4  key-06.m4a
d75885a14446c920891d13d01ccb5a06066459ffbd705604040730434b526a1a  key-07.m4a
aa97f58d4e195ab902e343aeba01f084e6b6c035cb2ef77dbbdc1cd0d12ca6d1  key-08.m4a
7d4119af8fac967fae17fca2c641baac483f532a1a2b1d09cc2600a53f1b711f  punctuation.m4a
3243b599140325ce6dde066376ec4410dd7bed2e3755a19c4f45461bad0cebc4  return.m4a
3cea6e2e430f06b6fa17f55986b177197a1ddcc6389d65bb37b62ed550278e0f  space.m4a
```
