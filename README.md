# 如意 Ruyi

你说一句，它看着屏幕，替你动手操作 Mac。
Tell your Mac what you want. Ruyi looks at the screen and works the mouse and keyboard for you.

**下载 Download**: [micleah.com/ruyi](https://micleah.com/ruyi/) (中文) · [micleah.com/ruyi/en](https://micleah.com/ruyi/en/) (English)

macOS 26, Apple silicon. 早期版本 / Early version.

## 中文

- 按 ⌥空格 打开面板，打字或说话。说「停」、双击 Esc、动一下鼠标，它就停。
- 删除、发送、付款、下载、安装这类动作，它按按钮的名字认出来，先停下来问你。密码框不碰。没名字的按钮和读不到网址的网页也会问，但认不全：少见的语言、用图片画的按钮可能漏掉，要紧的事请看着它做。
- 模型自己选：阿里云百炼、OpenRouter、Claude、OpenAI、Gemini、DeepSeek，或本机的 Ollama。用网上的模型时，屏幕画面会发给你选的那一家；用本机模型就不出这台 Mac。
- 你说的话只在本机识别。API key 只存在钥匙串。

自己编译（要 Xcode 命令行工具）：

```bash
./build.sh
```

它会编译、跑安全规则自测，再装到 `~/Applications/如意.app`。没有签名证书时用临时签名，每次重新编译后要重新给「屏幕录制」和「辅助功能」权限；有证书就设 `SIGN_ID`。

自己编译的版本不会发送出错记录。`./build.sh test` 编出认测试参数的版本，只留在 `build/` 里，别长期装着。

## English

- Press ⌥Space, then type or speak. Say "stop", press Esc twice or move the mouse and it stops.
- It stops and asks before it deletes, sends, pays, downloads or installs, going by the name of the button. It never touches password fields. It also asks about buttons with no name and pages it cannot identify, but it cannot catch everything: rarer languages and buttons drawn as pictures may slip through, so watch it when it matters.
- Bring your own model: Alibaba Cloud Bailian, OpenRouter, Claude, OpenAI, Gemini, DeepSeek, or Ollama on your Mac. With an online model, pictures of your screen go to the provider you chose. With a local model they stay on your Mac.
- Speech is recognised on your Mac. API keys are stored only in Keychain.

To build it yourself (needs the Xcode command line tools), run `./build.sh`. It compiles, runs the safety self-tests and installs to `~/Applications/如意.app`. Without a signing certificate it signs ad hoc, so macOS asks for Screen Recording and Accessibility again after each build. Set `SIGN_ID` to use your own certificate.

Builds you make yourself never send problem reports. `./build.sh test` makes a build that accepts test arguments; it stays in `build/` and should not be installed.

## 代码 Source

| File | What it does |
|---|---|
| `Agent.swift` | 主循环 main loop |
| `Guard.swift` | 动手前的安全规则 safety rules checked before every action |
| `Eyes.swift`, `Sight.swift` | 看屏幕 screen capture |
| `Body.swift` | 鼠标键盘、读控件 mouse, keyboard and controls |
| `Brain.swift`, `Source.swift` | 各家模型 model providers |
| `Ears.swift`, `Mouth.swift` | 听和说 speech in and out |
| `Files.swift`, `Ledger.swift` | 文件动作和撤回 file jobs and undo |

代码注释是中文。Code comments are in Chinese.

## 许可证 License

[MIT](LICENSE)
