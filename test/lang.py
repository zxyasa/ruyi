"""给人看的中文必须写成 L("中文", "English"),漏了就编译不过。日志(Log.write)和带「(测试)」的行不算"""
import re
import sys
from pathlib import Path

SHOWN = re.compile(r'(?:(?:Text|Button|Label|Menu|Picker|Toggle|TextField|SecureField|LabeledContent|Failure|\.help|\.accessibilityLabel|\.ask|\.refuse|round|speak|withTitle:|messageText =|informativeText =|status =|problem =|title =)\s*\(?\s*|\b(?:log|say)\("[^"]*", |round\("[^"]*", )"[^"]*[\u4e00-\u9fff]')
bad = [f"{p.name}:{n} {line.strip()[:110]}" for p in sorted((Path(__file__).parent.parent / "Sources").glob("*.swift")) for n, line in enumerate(p.read_text().splitlines(), 1)
       for m in SHOWN.finditer(line) if "语言 / Language" not in line and "(测试)" not in line]
print("\n".join(["❌ 还有没配英文的字:", *bad]) if bad else "✅ 界面文字都有中英两份"); sys.exit(bool(bad))
