#!/usr/bin/env python3
"""
给 anisette-server-rs 打补丁：让 Identifier::decode 兼容 SideStore 的 hex identifier。

背景：SideStore issue #1778 —— SideStore 0.6/0.7 的 V3 客户端把 16 字节 identifier
序列化为 32 位小写 hex 字符串，而 anisette-server-rs 严格要求标准 Base64（解码后
必须正好 16 字节）。结果 provisioning 阶段服务端回 InvalidIdentifier，SideStore 显示
"anisette server returned http status -1"。

用法（在你 fork 的 anisette-server-rs 仓库根目录执行）：
    python3 apply_hex_fix.py /path/to/anisette-server-rs

脚本会修改 crates/anisette/src/protocol.rs 里的 Identifier::decode 函数，
在严格 Base64 校验之前插入 hex 兼容分支。重复执行是幂等的。
"""
import sys
from pathlib import Path

OLD = '''    pub fn decode(encoded: &str) -> Result<Self, InputError> {
        let bytes = decode_binary(encoded, 16).map_err(|_| InputError::InvalidIdentifier)?;
        Ok(Self(
            bytes
                .try_into()
                .map_err(|_| InputError::InvalidIdentifier)?,
        ))
    }'''

NEW = '''    pub fn decode(encoded: &str) -> Result<Self, InputError> {
        // SideStore 0.6/0.7 V3 compatibility (SideStore#1778): its client sends
        // the 16-byte identifier as 32 lowercase hex characters instead of
        // padded standard Base64, in both the WS GiveIdentifier reply and the
        // POST /v3/get_headers body. A 32-char hex string is also valid Base64
        // alphabet but decodes to 24 bytes, so the strict path below rejects
        // it -- accept the hex form explicitly first.
        if encoded.len() == 32 && encoded.bytes().all(|b| b.is_ascii_hexdigit()) {
            let mut bytes = [0u8; 16];
            for (slot, pair) in bytes.iter_mut().zip(encoded.as_bytes().chunks_exact(2)) {
                let hi = (pair[0] as char).to_digit(16).unwrap_or(0) as u8;
                let lo = (pair[1] as char).to_digit(16).unwrap_or(0) as u8;
                *slot = (hi << 4) | lo;
            }
            return Ok(Self(bytes));
        }
        let bytes = decode_binary(encoded, 16).map_err(|_| InputError::InvalidIdentifier)?;
        Ok(Self(
            bytes
                .try_into()
                .map_err(|_| InputError::InvalidIdentifier)?,
        ))
    }'''

MARK = "// SideStore 0.6/0.7 V3 compatibility (SideStore#1778)"


def main() -> int:
    if len(sys.argv) != 2:
        print("用法: python3 apply_hex_fix.py /path/to/anisette-server-rs")
        return 2
    root = Path(sys.argv[1]).resolve()
    target = root / "crates" / "anisette" / "src" / "protocol.rs"
    if not target.is_file():
        print(f"找不到文件: {target}")
        return 1

    text = target.read_text(encoding="utf-8")
    if MARK in text:
        print("补丁已经应用过，跳过（幂等）。")
        return 0
    if OLD not in text:
        print("未找到目标函数，源码版本可能不符。")
        print("请确认这是 fdkevin0/anisette-server-rs v0.2.1 或相近版本的 protocol.rs")
        return 1

    target.write_text(text.replace(OLD, NEW, 1), encoding="utf-8")
    print(f"已打补丁: {target}")
    print("下一步：构建自定义镜像（见 Dockerfile 与 README）。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
