#!/usr/bin/env python3
"""ShePaw 更新清单 v2 签名工具（python3 标准库 + OpenSSL 3）。

契约见 docs/release/MANIFEST_V2.md。本模块是发布脚本与 verify_release.sh 的公共实现：

  sign(payload_text, key_path_or_pem_env=None) -> "ed25519:<base64>"
  verify(payload_text, signature, pubkey_hex)  -> bool
  canonical_payload(dict)                       -> str
  sign_bytes(data, key_path_or_pem_env=None)    -> "ed25519:<base64>"  # packageSignature

同一把私钥签两个对象：清单规范载荷（signature）与二进制原始字节
（packageSignature），客户端用同一个内置公钥分别验证。

签名使用 `openssl pkeyutl -sign -rawin`，验证时把 32 字节 hex 公钥补成
SubjectPublicKeyInfo DER（`302a300506032b6570032100` + raw），用
`openssl pkey -pubin -inform DER` 载入后再 `pkeyutl -verify -rawin`。

私钥优先级：显式参数（PEM 文本 / 文件路径 / `env:NAME`）
  > 环境变量 UPDATE_SIGNING_KEY（PEM 文本）
  > data/update_signing_key.pem（已 gitignore，绝不入库）。
"""
from __future__ import annotations

import argparse
import base64
import binascii
import datetime as dt
import hashlib
import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_KEY_PATH = ROOT / "data" / "update_signing_key.pem"
DEFAULT_PUBKEY_FILE = ROOT / "tool" / "update_public_key.hex"
PUBKEY_DER_PREFIX = bytes.fromhex("302a300506032b6570032100")
SIGNATURE_PREFIX = "ed25519:"
CHECKSUM_PREFIX = "sha256:"
PAYLOAD_PREFIX = "shepaw-update-manifest-v2"

# 规范载荷固定行序；改动这里必须同步 MANIFEST_V2.md、Dart、Rust 三方。
PAYLOAD_FIELDS = (
    "schemaVersion",
    "channel",
    "platform",
    "arch",
    "version",
    "buildNumber",
    "seq",
    "releaseDate",
    "expiry",
    "downloadUrl",
    "fileSize",
    "checksum",
    "isMandatory",
    "rollout",
    "yanked",
    "minSupportedVersion",
    "minCliVersion",
)
OPTIONAL_PAYLOAD_FIELDS = frozenset({"expiry", "minSupportedVersion", "minCliVersion"})

PLATFORMS = frozenset({"macos", "android", "ios", "windows", "linux"})
ARCHES = frozenset({"universal", "arm64", "x86_64", "aarch64"})
CHANNELS = frozenset({"stable", "beta"})
URL_HOST_ALLOWLIST = frozenset(
    {
        "release.shepaw.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
    }
)
# iOS（capability==store）商店地址白名单，与 Dart kUpdateAllowedStoreHosts /
# kUpdateAllowedStoreSchemes、isAllowedStoreUrl 完全同口径。
STORE_URL_HOST_ALLOWLIST = frozenset(
    {"apps.apple.com", "testflight.apple.com", "itunes.apple.com"}
)
STORE_URL_SCHEMES = frozenset({"https", "itms-apps"})
VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
VERSION_TOKEN_RE = re.compile(
    r"(?<![0-9A-Za-z.])v?([0-9]+\.[0-9]+\.[0-9]+)(?![0-9A-Za-z.+\-])"
)
VERSION_MAP_LINE_RE = re.compile(
    r"^\s*([A-Za-z0-9_.-]+)\s*[=:\s]\s*v?([0-9]+\.[0-9]+\.[0-9]+)\s*(?:#.*)?$"
)
VERSION_MAP_DEFAULT_KEYS = frozenset({"version", "cli", "default"})
BUILD_RE = re.compile(r"^[0-9]+$")
HEX64_RE = re.compile(r"^[0-9a-fA-F]{64}$")
# 发布端安全整数上界：Python 任意精度、Rust u64、Dart int 64 位（且
# jsonDecode 会把超 2^63 的字面量变成 double）。发布端先卡住，否则一份
# 「合法签名清单」在某一端会被类型拒绝或静默饱和，造成验签/决策分叉。
MAX_JSON_INT = 2**53 - 1
ASSET_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]*$")
ISO_UTC_RE = re.compile(
    r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?(?:Z|\+00:00)$"
)


def _is_version_map_key(key: str) -> bool:
    return bool(re.fullmatch(r"[a-z0-9]+-(?:aarch64|x86_64|arm64|universal)", key)) or (
        key.lower() in VERSION_MAP_DEFAULT_KEYS
    )


def parse_cli_version(text: str) -> str:
    """从 `shepaw --version` 输出里解析唯一的 x.y.z；拒绝含糊/无版本信息。"""
    matches = set(VERSION_TOKEN_RE.findall(text))
    if not matches:
        raise ValueError("没有可识别的 x.y.z 版本信息")
    if len(matches) > 1:
        raise ValueError("版本信息含多个不同版本: " + ", ".join(sorted(matches)))
    version = matches.pop()
    if not VERSION_RE.fullmatch(version):
        raise ValueError(f"版本不是 x.y.z: {version}")
    return version


def parse_cli_version_file(text: str, target: str | None = None) -> str:
    """版本文件：纯版本文本，或每行 `macos-aarch64=0.1.1` 的目标映射。

    `version=0.1.1` / `default=0.1.1` 作为所有目标的缺省值；映射里出现不同版本
    直接报错（同一批 CLI 清单必须使用同一个 CLI 版本）。
    """
    mapping: dict[str, str] = {}
    plain_lines: list[str] = []
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        match = VERSION_MAP_LINE_RE.match(line)
        if match and _is_version_map_key(match.group(1)):
            mapping[match.group(1).lower()] = match.group(2)
        else:
            plain_lines.append(line)
    if not mapping and not plain_lines:
        raise ValueError("版本文件为空")
    if mapping:
        candidates = set(mapping.values()) | set(VERSION_TOKEN_RE.findall(text))
        if len(candidates) > 1:
            raise ValueError("版本文件里各目标版本不一致: " + ", ".join(sorted(candidates)))
        if target:
            key = target.lower()
            for fallback in ("version", "default", "cli"):
                if key in mapping:
                    break
                key = fallback
            if key not in mapping:
                raise ValueError(f"版本文件缺少目标 {target} 的版本（也没有 version 缺省值）")
            return mapping[key]
        return next(iter(candidates))
    return parse_cli_version("\n".join(plain_lines))


def cli_version_from_binary(path: str | Path) -> tuple[str, int, str]:
    """执行 `<bin> --version` 并解析版本。

    返回 (version, code, reason)：code=0 成功；code=2 表示本机无法执行该二进制
    （交叉编译 / 缺执行位），调用方可以改用显式版本声明；code=1 是硬失败
    （命令失败、超时或输出没有版本信息），必须拒绝签名/发布。
    """
    binary = Path(path)
    if not binary.is_file():
        return "", 2, f"找不到 CLI 二进制: {binary}"
    if not os.access(str(binary), os.X_OK):
        return "", 2, f"CLI 二进制不可在本机执行（缺执行位）: {binary}"
    if binary.suffix.lower() == ".exe" and sys.platform != "win32":
        return "", 2, f"CLI 二进制是 Windows .exe，无法在本机执行: {binary}"
    try:
        result = subprocess.run(
            [str(binary), "--version"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=20,
            check=False,
        )
    except OSError as exc:
        return "", 2, f"CLI 二进制无法在本机执行（架构/格式不支持）: {binary}: {exc}"
    except subprocess.TimeoutExpired:
        return "", 1, f"CLI 二进制 --version 超时（拒绝在无版本信息的文件上签名）: {binary}"
    if result.returncode != 0:
        stderr = result.stderr.decode("utf-8", "replace").strip().splitlines()
        detail = stderr[0] if stderr else "无 stderr"
        return "", 1, f"CLI 二进制 --version 返回 {result.returncode}: {detail}"
    output = (result.stdout + result.stderr).decode("utf-8", "replace")
    try:
        return parse_cli_version(output), 0, "OK"
    except ValueError as exc:
        return "", 1, f"CLI 二进制 --version 输出无有效版本信息（{exc}）: {binary}"


class SigningError(RuntimeError):
    """密钥缺失、OpenSSL 调用失败等不可恢复错误。"""


# --------------------------------------------------------------------------- #
# 规范载荷
# --------------------------------------------------------------------------- #
def canonical_payload(manifest: dict) -> str:
    """按 MANIFEST_V2.md §2 生成签名字符串：固定行序、无尾随换行。"""
    if not isinstance(manifest, dict):
        raise TypeError("manifest 必须是 dict")
    lines = [PAYLOAD_PREFIX]
    for name in PAYLOAD_FIELDS:
        if name not in manifest or manifest[name] is None:
            if name not in OPTIONAL_PAYLOAD_FIELDS:
                raise ValueError(f"规范载荷缺少必填字段 {name}")
            lines.append("")
            continue
        value = manifest[name]
        if isinstance(value, bool):
            lines.append("true" if value else "false")
        elif isinstance(value, int):
            lines.append(str(value))
        elif isinstance(value, str):
            lines.append(value)
        else:
            raise TypeError(f"规范载荷字段 {name} 类型非法: {type(value).__name__}")
    return "\n".join(lines)


# --------------------------------------------------------------------------- #
# 密钥与 OpenSSL
# --------------------------------------------------------------------------- #
def _openssl(args: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["openssl", *[str(a) for a in args]],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


def _resolve_private_key(key_path_or_pem_env=None) -> str:
    """返回 PEM 文本。私钥绝不出现在命令行参数或日志里。"""
    if key_path_or_pem_env:
        spec = str(key_path_or_pem_env)
        if spec.startswith("env:"):
            name = spec[4:]
            pem = os.environ.get(name)
            if not pem:
                raise SigningError(f"环境变量 {name} 未设置或为空")
        elif "-----BEGIN" in spec:
            pem = spec
        else:
            path = Path(spec)
            if not path.is_file():
                raise SigningError(f"找不到私钥文件: {path}")
            pem = path.read_text(encoding="utf-8")
    else:
        env_pem = os.environ.get("UPDATE_SIGNING_KEY")
        if env_pem:
            pem = env_pem
        elif DEFAULT_KEY_PATH.is_file():
            pem = DEFAULT_KEY_PATH.read_text(encoding="utf-8")
        else:
            raise SigningError(
                "缺少 Ed25519 私钥：请设置 UPDATE_SIGNING_KEY（PEM 文本）或放置 "
                f"{DEFAULT_KEY_PATH}；拒绝生成无签名清单"
            )
    if "-----BEGIN" not in pem or "PRIVATE KEY-----" not in pem:
        raise SigningError("私钥不是合法的 PEM 文本（缺少 BEGIN ... PRIVATE KEY 标记）")
    return pem


def _write_private_key(pem: str, directory: Path) -> Path:
    path = directory / "signing-key.pem"
    fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(pem)
    except BaseException:
        try:
            os.close(fd)
        except OSError:
            pass
        raise
    return path


def _write_public_key_pem(pubkey_hex: str, directory: Path) -> Path:
    """从 32 字节 hex 重建 Ed25519 SubjectPublicKeyInfo DER 并转成 PEM。"""
    try:
        raw = bytes.fromhex(re.sub(r"\s+", "", pubkey_hex))
    except (ValueError, TypeError) as exc:
        raise SigningError(f"公钥 hex 非法: {exc}") from exc
    if len(raw) != 32:
        raise SigningError(f"公钥必须是 32 字节 hex（当前 {len(raw)} 字节）")
    der_path = directory / "public.der"
    der_path.write_bytes(PUBKEY_DER_PREFIX + raw)
    pem_path = directory / "public.pem"
    result = _openssl(
        ["pkey", "-pubin", "-inform", "DER", "-in", str(der_path), "-out", str(pem_path)]
    )
    if result.returncode != 0:
        raise SigningError(
            "openssl pkey -pubin -inform DER 失败: "
            + result.stderr.decode("utf-8", "replace").strip()
        )
    return pem_path


def public_key_hex(key_path_or_pem_env=None) -> str:
    """从私钥导出 32 字节公钥 hex（setup_update_signing.sh / 轮换核对用）。"""
    pem = _resolve_private_key(key_path_or_pem_env)
    with tempfile.TemporaryDirectory(prefix="shepaw-pubkey-") as tmp:
        directory = Path(tmp)
        key_path = _write_private_key(pem, directory)
        der_path = directory / "private-pubout.der"
        result = _openssl(
            ["pkey", "-in", str(key_path), "-pubout", "-outform", "DER", "-out", str(der_path)]
        )
        if result.returncode != 0:
            raise SigningError(
                "openssl pkey -pubout -outform DER 失败: "
                + result.stderr.decode("utf-8", "replace").strip()
            )
        der = der_path.read_bytes()
    if not der.startswith(PUBKEY_DER_PREFIX) or len(der) != 44:
        raise SigningError("私钥不是 Ed25519 或导出的公钥 DER 格式异常")
    return der[-32:].hex()


def _sign_input(in_path: Path | str, key_path_or_pem_env=None) -> bytes:
    pem = _resolve_private_key(key_path_or_pem_env)
    with tempfile.TemporaryDirectory(prefix="shepaw-sign-") as tmp:
        directory = Path(tmp)
        key_path = _write_private_key(pem, directory)
        sig_path = directory / "signature.bin"
        result = _openssl(
            [
                "pkeyutl", "-sign", "-rawin",
                "-inkey", str(key_path),
                "-in", str(in_path),
                "-out", str(sig_path),
            ]
        )
        if result.returncode != 0:
            raise SigningError(
                "openssl pkeyutl -sign -rawin 失败: "
                + result.stderr.decode("utf-8", "replace").strip()
            )
        return sig_path.read_bytes()


def _verify_input(
    in_path: Path | str, signature: str, pubkey_hex: str
) -> tuple[bool, str]:
    if not isinstance(signature, str) or not signature.startswith(SIGNATURE_PREFIX):
        return False, f"签名格式错误，应为 {SIGNATURE_PREFIX}<base64>"
    try:
        sig_bytes = base64.b64decode(signature[len(SIGNATURE_PREFIX):], validate=True)
    except (binascii.Error, ValueError) as exc:
        return False, f"签名 base64 解码失败: {exc}"
    if not sig_bytes:
        return False, "签名为空"
    try:
        with tempfile.TemporaryDirectory(prefix="shepaw-verify-") as tmp:
            directory = Path(tmp)
            pub_path = _write_public_key_pem(pubkey_hex, directory)
            sig_path = directory / "signature.bin"
            sig_path.write_bytes(sig_bytes)
            result = _openssl(
                [
                    "pkeyutl", "-verify", "-rawin", "-pubin",
                    "-inkey", str(pub_path),
                    "-sigfile", str(sig_path),
                    "-in", str(in_path),
                ]
            )
            if result.returncode != 0:
                stderr = result.stderr.decode("utf-8", "replace").strip()
                first_line = stderr.splitlines()[0] if stderr else "OpenSSL 返回非 0"
                return False, f"Ed25519 验签失败: {first_line}"
    except SigningError as exc:
        return False, str(exc)
    return True, "OK"


def sign(payload_text: str, key_path_or_pem_env=None) -> str:
    """对规范载荷文本签名，返回 `ed25519:<base64>`。"""
    if not isinstance(payload_text, str):
        raise TypeError("payload_text 必须是 str")
    with tempfile.TemporaryDirectory(prefix="shepaw-sign-payload-") as tmp:
        payload_path = Path(tmp) / "payload.txt"
        payload_path.write_bytes(payload_text.encode("utf-8"))
        sig = _sign_input(payload_path, key_path_or_pem_env)
    return SIGNATURE_PREFIX + base64.b64encode(sig).decode("ascii")


def verify(payload_text: str, signature: str, pubkey_hex: str) -> bool:
    """验证规范载荷的清单签名；任何异常输入都返回 False。"""
    if not isinstance(payload_text, str):
        return False
    with tempfile.TemporaryDirectory(prefix="shepaw-verify-payload-") as tmp:
        payload_path = Path(tmp) / "payload.txt"
        payload_path.write_bytes(payload_text.encode("utf-8"))
        ok, _ = _verify_input(payload_path, signature, pubkey_hex)
    return ok


def sign_bytes(data: bytes, key_path_or_pem_env=None) -> str:
    """对任意字节（如 CLI 二进制）签名，返回 `ed25519:<base64>`。

    与 sign() 用同一把私钥；区别只在签名对象：sign() 签规范载荷文本，
    sign_bytes() 签下载到的文件原始字节（packageSignature）。
    """
    if not isinstance(data, (bytes, bytearray, memoryview)):
        raise TypeError("data 必须是 bytes")
    with tempfile.TemporaryDirectory(prefix="shepaw-sign-bytes-") as tmp:
        in_path = Path(tmp) / "bytes.bin"
        in_path.write_bytes(bytes(data))
        sig = _sign_input(in_path, key_path_or_pem_env)
    return SIGNATURE_PREFIX + base64.b64encode(sig).decode("ascii")


def verify_bytes(data: bytes, signature: str, pubkey_hex: str) -> tuple[bool, str]:
    """验证文件原始字节签名，返回 (是否通过, 原因)。"""
    if not isinstance(data, (bytes, bytearray, memoryview)):
        return False, "data 必须是 bytes"
    with tempfile.TemporaryDirectory(prefix="shepaw-verify-bytes-") as tmp:
        in_path = Path(tmp) / "bytes.bin"
        in_path.write_bytes(bytes(data))
        return _verify_input(in_path, signature, pubkey_hex)


def sign_file(file_path: str | Path, key_path_or_pem_env=None) -> str:
    """对文件原始字节签名（CLI 的 packageSignature），复用 sign_bytes。"""
    path = Path(file_path)
    if not path.is_file():
        raise SigningError(f"找不到待签名文件: {path}")
    return sign_bytes(path.read_bytes(), key_path_or_pem_env)


def verify_file(file_path: str | Path, signature: str, pubkey_hex: str) -> tuple[bool, str]:
    """验证文件原始字节签名，返回 (是否通过, 原因)。"""
    path = Path(file_path)
    if not path.is_file():
        return False, f"找不到待校验文件: {path}"
    return verify_bytes(path.read_bytes(), signature, pubkey_hex)


def default_pubkey_hex() -> str:
    if not DEFAULT_PUBKEY_FILE.is_file():
        raise SigningError(f"找不到内置公钥文件: {DEFAULT_PUBKEY_FILE}")
    text = re.sub(r"\s+", "", DEFAULT_PUBKEY_FILE.read_text(encoding="utf-8"))
    if not re.fullmatch(r"[0-9a-fA-F]{64}", text):
        raise SigningError(f"{DEFAULT_PUBKEY_FILE} 不是 64 位 hex")
    return text.lower()


# --------------------------------------------------------------------------- #
# 清单校验
# --------------------------------------------------------------------------- #
def _parse_utc(value: str) -> dt.datetime:
    if not isinstance(value, str) or not ISO_UTC_RE.fullmatch(value):
        raise ValueError("必须是 ISO8601 UTC（如 2026-11-14T08:00:00Z）")
    parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.utcoffset() != dt.timedelta(0):
        raise ValueError("时区必须是 UTC")
    return parsed


def _sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def validate_download_url(url: str) -> list[str]:
    """downloadUrl / 重定向逐跳共用：https + host 白名单 + 443 + 无 userinfo。

    三端同口径的「先按原始串拒」很重要：urllib.parse.urlsplit 会静默吞掉
    \\n / \\r / \\t，签发含控制字符的 downloadUrl 会让规范载荷变成 19 行，
    而 App 的 isAllowedUpdateUrl 会拒这份自己签出来的清单。
    """
    errors: list[str] = []
    if not isinstance(url, str) or not url:
        return ["downloadUrl 不能为空"]
    if any(ord(ch) < 0x20 or ord(ch) == 0x7F or ch.isspace() or ch == "\\" for ch in url):
        return ["downloadUrl 含非法控制/空白/反斜杠字符"]
    try:
        parts = urllib.parse.urlsplit(url)
        port = parts.port
    except ValueError:
        return ["downloadUrl 端口非法"]
    # authority 原文校验：拒绝 userinfo 的 @、percent-encoded host
    # （github%2Ecom 在 Dart 会被解成 github.com）、以及非字面 ":443" 端口。
    authority = parts.netloc
    if "@" in authority or "%" in authority:
        errors.append("downloadUrl authority 不允许 @ / 百分号编码")
    if ":" in authority.rsplit("]", 1)[-1]:
        port_text = authority.rsplit(":", 1)[1]
        if port_text != "443":
            errors.append(f"downloadUrl 端口只允许字面 443: {port_text!r}")
    host = (parts.hostname or "").lower()
    if parts.scheme != "https":
        errors.append("downloadUrl 必须是 https")
    if parts.username or parts.password:
        errors.append("downloadUrl 不允许携带 userinfo")
    if port not in (None, 443):
        errors.append(f"downloadUrl 端口不在白名单: {port}")
    if host not in URL_HOST_ALLOWLIST:
        errors.append(
            f"downloadUrl host 不在白名单 {sorted(URL_HOST_ALLOWLIST)}: {host or '(空)'}"
        )
    return errors


def validate_store_url(url: str) -> list[str]:
    """iOS store 清单的 downloadUrl：与 Dart isAllowedStoreUrl 同口径。

    `https://`（可带 :443）或 `itms-apps://`（不允许端口）；host 必须是
    apps.apple.com / testflight.apple.com / itunes.apple.com；拒绝 userinfo、
    控制字符、空白和非白名单端口。商店地址不是下载物，不走扩展名检查。
    """
    if not isinstance(url, str) or not url:
        return ["iOS storeUrl 不能为空"]
    # 与 validate_download_url / Dart isAllowedStoreUrl 同口径：整串拒控制字符
    # （含 DEL 0x7f）、Unicode 空白、反斜杠；authority 另拒 @ 与百分号编码，
    # 端口只接受 https 的字面 ":443"。否则会签发客户端拒收的 iOS 清单。
    if any(ord(ch) < 0x20 or ord(ch) == 0x7F or ch.isspace() or ch == "\\" for ch in url):
        return ["iOS storeUrl 含非法控制/空白/反斜杠字符"]
    try:
        parts = urllib.parse.urlsplit(url)
        port = parts.port
    except ValueError:
        return ["iOS storeUrl 端口非法"]
    scheme = parts.scheme.lower()
    host = (parts.hostname or "").lower()
    authority = parts.netloc
    errors: list[str] = []
    if scheme not in STORE_URL_SCHEMES:
        errors.append(f"iOS storeUrl scheme 只允许 https / itms-apps: {scheme or '(空)'}")
    if "@" in authority or "%" in authority:
        errors.append("iOS storeUrl authority 不允许 @ / 百分号编码")
    if ":" in authority.rsplit("]", 1)[-1]:
        port_text = authority.rsplit(":", 1)[1]
        if scheme != "https" or port_text != "443":
            errors.append(f"iOS storeUrl 端口只允许 https 的字面 443: {port_text!r}")
    if parts.username or parts.password:
        errors.append("iOS storeUrl 不允许携带 userinfo")
    if port is not None and (scheme != "https" or port != 443):
        errors.append(f"iOS storeUrl 端口不在白名单: {port}")
    if host not in STORE_URL_HOST_ALLOWLIST:
        errors.append(
            f"iOS storeUrl host 不在白名单 {sorted(STORE_URL_HOST_ALLOWLIST)}: {host or '(空)'}"
        )
    return errors


def validate_manifest_url(manifest: dict) -> list[str]:
    """非 iOS 走下载 host 白名单；iOS store 清单改走商店白名单。"""
    if manifest.get("platform") == "ios":
        return validate_store_url(manifest["downloadUrl"])
    return validate_download_url(manifest["downloadUrl"])


def validate_manifest(
    manifest: dict,
    require_signature: bool = True,
    now: dt.datetime | None = None,
    require_package_signature: bool = False,
) -> list[str]:
    """字段 / 类型 / 枚举 / URL / 日期 / seq / 过期校验，返回错误列表。"""
    errors: list[str] = []
    if not isinstance(manifest, dict):
        return ["清单不是 JSON 对象"]

    if manifest.get("schemaVersion") != 2 or isinstance(manifest.get("schemaVersion"), bool):
        errors.append("schemaVersion 必须是整数 2（v1/缺失一律拒绝）")

    strings = (
        "channel", "platform", "arch", "version", "buildNumber", "releaseDate",
        "downloadUrl", "checksum", "description",
    )
    if require_signature:
        strings += ("signature",)
    for name in strings:
        if not isinstance(manifest.get(name), str):
            errors.append(f"{name} 缺失或不是 string")
    for name in ("schemaVersion", "seq", "fileSize", "rollout"):
        value = manifest.get(name)
        if not isinstance(value, int) or isinstance(value, bool):
            errors.append(f"{name} 缺失或不是 int")
        elif not 0 <= value <= MAX_JSON_INT:
            errors.append(f"{name} 必须在 0..{MAX_JSON_INT}（发布端安全整数上界）")
    for name in ("isMandatory", "yanked"):
        if not isinstance(manifest.get(name), bool):
            errors.append(f"{name} 缺失或不是 bool")
    for name in ("expiry", "minSupportedVersion", "minCliVersion", "packageSignature"):
        if name in manifest and not isinstance(manifest[name], str):
            errors.append(f"{name} 必须是 string")
    if "minMacOSVersion" in manifest and not isinstance(manifest["minMacOSVersion"], str):
        errors.append("minMacOSVersion 必须是 string")
    if "minAndroidSdk" in manifest and (
        not isinstance(manifest["minAndroidSdk"], int)
        or isinstance(manifest["minAndroidSdk"], bool)
    ):
        errors.append("minAndroidSdk 必须是 int")

    if errors:
        return errors

    if manifest["channel"] not in CHANNELS:
        errors.append(f"channel 非法: {manifest['channel']}")
    if manifest["platform"] not in PLATFORMS:
        errors.append(f"platform 非法: {manifest['platform']}")
    if manifest["arch"] not in ARCHES:
        errors.append(f"arch 非法: {manifest['arch']}")
    if not VERSION_RE.fullmatch(manifest["version"]):
        errors.append(f"version 必须是 x.y.z 三段数字: {manifest['version']}")
    elif any(int(part) > MAX_JSON_INT for part in manifest["version"].split(".")):
        errors.append(f"version 段超过发布端安全整数上界 {MAX_JSON_INT}")
    if not BUILD_RE.fullmatch(manifest["buildNumber"]):
        errors.append(f"buildNumber 必须是十进制字符串: {manifest['buildNumber']}")
    elif int(manifest["buildNumber"]) > MAX_JSON_INT:
        errors.append(f"buildNumber 超过发布端安全整数上界 {MAX_JSON_INT}")
    # R3#5：可选版本字段也必须是严格 x.y.z，禁止空白/前后空格/非法版本。
    # canonical_payload 仍原样写值（不 trim）；Rust 侧同步不再 trim。
    for name in ("minSupportedVersion", "minCliVersion"):
        if name in manifest:
            value = manifest[name]
            if not VERSION_RE.fullmatch(value):
                errors.append(f"{name} 必须是严格 x.y.z（禁止空白/前后空格）: {value!r}")
            elif any(int(part) > MAX_JSON_INT for part in value.split(".")):
                errors.append(f"{name} 段超过发布端安全整数上界 {MAX_JSON_INT}")
    if manifest["seq"] <= 0:
        errors.append("seq 必须是正整数（拒绝重放/降级）")
    if not 0 <= manifest["rollout"] <= 100:
        errors.append("rollout 必须在 0–100")
    if manifest["fileSize"] < 0:
        errors.append("fileSize 不能为负")

    for name in ("releaseDate", "expiry"):
        value = manifest.get(name, "")
        if not value:
            if name == "releaseDate":
                errors.append("releaseDate 不能为空")
            elif name in manifest:
                # Rust/Dart 都拒空串 expiry；可选字段应当缺失而不是给空串，
                # 否则同一份清单在发布端能通过、客户端却被拒。
                errors.append("expiry 不能是空串（不设过期请省略该字段）")
            continue
        try:
            parsed = _parse_utc(value)
        except ValueError as exc:
            errors.append(f"{name} 格式非法: {exc}")
            continue
        if name == "expiry" and parsed <= (now or dt.datetime.now(dt.timezone.utc)):
            errors.append(f"expiry 已过期: {value}")

    checksum = manifest["checksum"]
    if not checksum.startswith(CHECKSUM_PREFIX) or not HEX64_RE.fullmatch(
        checksum[len(CHECKSUM_PREFIX):]
    ):
        errors.append("checksum 必须是 sha256:<64 hex>")
    if require_signature and not manifest["signature"].startswith(SIGNATURE_PREFIX):
        errors.append("signature 必须是 ed25519:<base64>")
    package_signature = manifest.get("packageSignature", "")
    if require_package_signature and not package_signature:
        errors.append("packageSignature 缺失（CLI 清单必填：二进制原始字节签名）")
    if package_signature and not package_signature.startswith(SIGNATURE_PREFIX):
        errors.append("packageSignature 必须是 ed25519:<base64>")

    # 非 iOS 与 --online 逐跳重验共用同一份 URL 白名单；iOS 走商店白名单。
    errors.extend(validate_manifest_url(manifest))
    return errors


def asset_name(manifest: dict) -> str:
    """从 downloadUrl 取产物文件名（本地查找用）。"""
    path = urllib.parse.urlsplit(str(manifest.get("downloadUrl", ""))).path
    name = posixpath.basename(path)
    if not ASSET_NAME_RE.fullmatch(name):
        raise SigningError(f"downloadUrl 里的产物文件名不合法: {name!r}")
    return name


def find_artifact(manifest: dict, search_dirs: list[Path]) -> Path | None:
    name = asset_name(manifest)
    for directory in search_dirs:
        candidate = directory / name
        if candidate.is_file():
            return candidate
    return None


def verify_manifest(
    manifest: dict,
    search_dirs: list[Path],
    pubkey_hex: str,
    now: dt.datetime | None = None,
    require_package_signature: bool = False,
) -> list[str]:
    """完整离线校验（不含联网），返回具体失败原因列表；空列表即通过。"""
    errors = validate_manifest(
        manifest, now=now, require_package_signature=require_package_signature
    )
    if errors:
        return errors

    try:
        payload = canonical_payload(manifest)
    except (TypeError, ValueError) as exc:
        return [f"规范载荷生成失败: {exc}"]
    with tempfile.TemporaryDirectory(prefix="shepaw-verify-manifest-") as tmp:
        payload_path = Path(tmp) / "payload.txt"
        payload_path.write_bytes(payload.encode("utf-8"))
        ok, reason = _verify_input(payload_path, manifest["signature"], pubkey_hex)
    if not ok:
        errors.append(f"清单签名无效（canonical payload 或公钥不匹配）: {reason}")

    if manifest.get("platform") == "ios":
        # iOS store 不下载：fileSize/checksum 是签名载荷里的合法占位值，
        # 没有本地同名产物，也不做 size/sha256/packageSignature 实算比对。
        return errors

    try:
        artifact = find_artifact(manifest, search_dirs)
    except SigningError as exc:
        return errors + [str(exc)]
    if artifact is None:
        dirs = ", ".join(str(d) for d in search_dirs)
        errors.append(f"本地同名产物 {asset_name(manifest)} 不存在（已找: {dirs}）")
        return errors
    actual_size = artifact.stat().st_size
    if actual_size != manifest["fileSize"]:
        errors.append(
            f"fileSize 不一致: 清单 {manifest['fileSize']}，本地 {actual_size}（{artifact}）"
        )
    actual_hash = _sha256_file(artifact)
    if actual_hash != manifest["checksum"][len(CHECKSUM_PREFIX):].lower():
        errors.append(
            f"sha256 不一致: 清单 {manifest['checksum']}，本地 sha256:{actual_hash}（{artifact}）"
        )
    package_signature = manifest.get("packageSignature", "")
    if package_signature:
        ok, reason = verify_file(artifact, package_signature, pubkey_hex)
        if not ok:
            errors.append(f"packageSignature（二进制字节签名）无效: {reason}")
    return errors


def verify_manifest_file(
    path: str | Path,
    search_dirs: list[Path],
    pubkey_hex: str,
    require_package_signature: bool = False,
) -> tuple[dict | None, list[str]]:
    manifest_path = Path(path)
    try:
        with manifest_path.open("r", encoding="utf-8") as handle:
            manifest = json.load(handle)
    except (OSError, json.JSONDecodeError) as exc:
        return None, [f"无法读取 JSON: {exc}"]
    if not isinstance(manifest, dict):
        return None, ["清单不是 JSON 对象"]
    return manifest, verify_manifest(
        manifest, search_dirs, pubkey_hex, require_package_signature=require_package_signature
    )


def verify_artifact(manifest: dict, artifact: Path, pubkey_hex: str | None = None) -> list[str]:
    """比对给定文件与清单的 size + sha256（线上下载冒烟用）。"""
    if not artifact.is_file():
        return [f"文件不存在: {artifact}"]
    errors = []
    size = artifact.stat().st_size
    if size != manifest.get("fileSize"):
        errors.append(f"size 不一致: 清单 {manifest.get('fileSize')}，实际 {size}")
    actual = _sha256_file(artifact)
    checksum = manifest.get("checksum", "")
    if not isinstance(checksum, str) or checksum.lower() != CHECKSUM_PREFIX + actual:
        errors.append(f"sha256 不一致: 清单 {checksum}，实际 {CHECKSUM_PREFIX}{actual}")
    package_signature = manifest.get("packageSignature", "")
    if isinstance(package_signature, str) and package_signature:
        ok, reason = verify_file(
            artifact, package_signature, pubkey_hex or default_pubkey_hex()
        )
        if not ok:
            errors.append(f"packageSignature 无效: {reason}")
    return errors


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def _read_input(arg: str | None) -> str:
    if not arg or arg == "-":
        return sys.stdin.read()
    return Path(arg).read_text(encoding="utf-8")


def _read_json(arg: str | None) -> dict:
    text = _read_input(arg)
    obj = json.loads(text)
    if not isinstance(obj, dict):
        raise ValueError("JSON 顶层必须是对象")
    return obj


def _write_json(path: str, obj: dict) -> None:
    """序列化整个 JSON 对象；原子替换，避免留下无签名清单。"""
    text = json.dumps(obj, ensure_ascii=False, indent=2) + "\n"
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        "w", encoding="utf-8", dir=str(target.parent), prefix=".tmp-", delete=False
    ) as handle:
        handle.write(text)
        temp_name = handle.name
    os.replace(temp_name, target)
    # 默认 0600 的临时文件会挡住静态托管读取；清单不含机密，统一 0644。
    os.chmod(target, 0o644)


def _cli(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        description="ShePaw 更新清单 v2 签名 / 验签（MANIFEST_V2.md）"
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("canonical", aliases=["payload"], help="打印清单的规范载荷")
    p.add_argument("--file", help="清单 JSON；缺省读 stdin")

    p = sub.add_parser("sign", help="对 stdin/--file 的文本签名，输出 ed25519:<base64>")
    p.add_argument("--file", help="载荷文本；缺省读 stdin")
    p.add_argument("--key", help="私钥路径 / PEM 文本 / env:NAME")

    p = sub.add_parser("verify", help="验证载荷文本的签名")
    p.add_argument("--file", help="载荷文本；缺省读 stdin")
    p.add_argument("--signature", required=True)
    p.add_argument("--pubkey-hex", help="缺省取 tool/update_public_key.hex")

    p = sub.add_parser("sign-file", help="对文件原始字节签名（packageSignature）")
    p.add_argument("--file", required=True)
    p.add_argument("--key")

    p = sub.add_parser("sign-bytes", help="从 stdin 读二进制字节并签名（复用 sign_bytes）")
    p.add_argument("--key")

    p = sub.add_parser("verify-file", help="验证文件原始字节签名")
    p.add_argument("--file", required=True)
    p.add_argument("--signature", required=True)
    p.add_argument("--pubkey-hex")

    p = sub.add_parser("verify-bytes", help="从 stdin 读二进制字节并验签")
    p.add_argument("--signature", required=True)
    p.add_argument("--pubkey-hex")

    p = sub.add_parser("sign-manifest", help="给清单 JSON 补 signature 并写出")
    p.add_argument("--file", help="不含 signature 的清单 JSON；缺省读 stdin")
    p.add_argument("--out", required=True, help="输出 JSON 路径（原子写入）")
    p.add_argument("--key")
    p.add_argument("--pubkey-hex", help="签发后自检用；缺省取 tool/update_public_key.hex")
    p.add_argument("--skip-pubkey-check", action="store_true")
    p.add_argument(
        "--require-package-signature",
        action="store_true",
        help="要求 packageSignature（写 CLI 清单时用）",
    )

    p = sub.add_parser("verify-manifest", help="离线完整校验一份清单")
    p.add_argument("--file", required=True)
    p.add_argument("--dist", required=True, help="本地产物目录")
    p.add_argument("--artifact-dir", action="append", default=[], help="附加产物查找目录（可重复）")
    p.add_argument("--pubkey-hex")
    p.add_argument(
        "--require-package-signature",
        action="store_true",
        help="要求 packageSignature（latest-cli-*.json 必填）",
    )

    p = sub.add_parser("verify-artifact", help="比对下载/本地文件与清单 size+sha256")
    p.add_argument("--file", required=True, help="清单 JSON")
    p.add_argument("--artifact", required=True)
    p.add_argument("--pubkey-hex")

    p = sub.add_parser("field", help="打印清单某个字段（verify_release.sh 取 URL/seq 用）")
    p.add_argument("--file", required=True)
    p.add_argument("--key", required=True)

    p = sub.add_parser("asset-name", help="从清单 downloadUrl 取产物文件名")
    p.add_argument("--file", required=True)

    p = sub.add_parser("check-url", help="校验 https + host 白名单（重定向逐跳用）")
    p.add_argument("--url", required=True)
    p.add_argument("--platform", default="", help="传 ios 时改用商店 URL 白名单")

    p = sub.add_parser(
        "check-store-url",
        help="校验 iOS 商店地址白名单（与 Dart isAllowedStoreUrl 同口径）",
    )
    p.add_argument("--url", required=True)

    p = sub.add_parser(
        "cli-version",
        help="从 CLI --version 输出 / 版本文件解析严格 x.y.z（退出码 2 = 本机不可执行）",
    )
    p.add_argument("--bin", help="可执行 CLI 二进制，执行 <bin> --version")
    p.add_argument("--file", help="版本文件（纯版本或 target=x.y.z 映射）")
    p.add_argument("--text", help="直接解析文本")
    p.add_argument("--target", help="版本文件为映射时选择目标，如 macos-aarch64")

    p = sub.add_parser("pubkey", help="从私钥导出 32 字节公钥 hex")
    p.add_argument("--key")

    p = sub.add_parser("check-key", help="检查私钥可用且与内置公钥 hex 一致")
    p.add_argument("--key")
    p.add_argument("--pubkey-hex")

    args = parser.parse_args(argv)
    cmd = args.command

    if cmd in ("canonical", "payload"):
        sys.stdout.write(canonical_payload(_read_json(args.file)))
        return 0
    if cmd == "sign":
        print(sign(_read_input(args.file), args.key))
        return 0
    if cmd == "verify":
        pubkey = args.pubkey_hex or default_pubkey_hex()
        ok = verify(_read_input(args.file), args.signature, pubkey)
        print("OK" if ok else "FAILED: Ed25519 验签失败")
        return 0 if ok else 1
    if cmd == "sign-file":
        print(sign_file(args.file, args.key))
        return 0
    if cmd == "sign-bytes":
        print(sign_bytes(sys.stdin.buffer.read(), args.key))
        return 0
    if cmd == "verify-file":
        pubkey = args.pubkey_hex or default_pubkey_hex()
        ok, reason = verify_file(args.file, args.signature, pubkey)
        print("OK" if ok else f"FAILED: {reason}")
        return 0 if ok else 1
    if cmd == "verify-bytes":
        pubkey = args.pubkey_hex or default_pubkey_hex()
        ok, reason = verify_bytes(sys.stdin.buffer.read(), args.signature, pubkey)
        print("OK" if ok else f"FAILED: {reason}")
        return 0 if ok else 1
    if cmd == "sign-manifest":
        manifest = _read_json(args.file)
        errors = validate_manifest(
            manifest,
            require_signature=False,
            require_package_signature=args.require_package_signature,
        )
        if errors:
            print("清单字段不完整或非法，拒绝签发:", file=sys.stderr)
            for error in errors:
                print(f"  - {error}", file=sys.stderr)
            return 1
        payload = canonical_payload(manifest)
        signature = sign(payload, args.key)
        pubkey = args.pubkey_hex or default_pubkey_hex()
        if not args.skip_pubkey_check:
            if not verify(payload, signature, pubkey):
                print(
                    "签发后自检失败：私钥与 tool/update_public_key.hex（以及 App/CLI 内置公钥）"
                    " 不一致；请同步轮换或换回正确私钥",
                    file=sys.stderr,
                )
                return 1
        manifest["signature"] = signature
        _write_json(args.out, manifest)
        print(f"已签发 {args.out}")
        return 0
    if cmd == "verify-manifest":
        pubkey = args.pubkey_hex or default_pubkey_hex()
        dirs = [Path(args.dist), *[Path(d) for d in args.artifact_dir]]
        _, errors = verify_manifest_file(
            args.file, dirs, pubkey, require_package_signature=args.require_package_signature
        )
        if errors:
            print(f"校验失败 {args.file}:", file=sys.stderr)
            for error in errors:
                print(f"  - {error}", file=sys.stderr)
            return 1
        print(f"OK {args.file}")
        return 0
    if cmd == "verify-artifact":
        manifest = _read_json(args.file)
        errors = verify_artifact(
            manifest, Path(args.artifact), args.pubkey_hex or default_pubkey_hex()
        )
        if errors:
            for error in errors:
                print(f"  - {error}", file=sys.stderr)
            return 1
        print(f"OK {args.artifact}")
        return 0
    if cmd == "field":
        value = _read_json(args.file).get(args.key)
        if isinstance(value, str):
            print(value)
            return 0
        if isinstance(value, bool):
            print("true" if value else "false")
            return 0
        if isinstance(value, int):
            print(value)
            return 0
        print(f"字段 {args.key} 缺失或不是 string/int/bool", file=sys.stderr)
        return 1
    if cmd == "asset-name":
        print(asset_name(_read_json(args.file)))
        return 0
    if cmd == "check-url":
        if args.platform == "ios":
            errors = validate_store_url(args.url)
        else:
            errors = validate_download_url(args.url)
        if errors:
            for error in errors:
                print(f"  - {error}", file=sys.stderr)
            return 1
        print(f"OK {args.url}")
        return 0
    if cmd == "check-store-url":
        errors = validate_store_url(args.url)
        if errors:
            for error in errors:
                print(f"  - {error}", file=sys.stderr)
            return 1
        print(f"OK {args.url}")
        return 0
    if cmd == "cli-version":
        if args.bin:
            version, code, reason = cli_version_from_binary(args.bin)
            if code:
                print(f"错误: {reason}", file=sys.stderr)
                return code
            print(version)
            return 0
        try:
            if args.file:
                version = parse_cli_version_file(
                    Path(args.file).read_text(encoding="utf-8"), args.target
                )
            elif args.text is not None:
                version = parse_cli_version(args.text)
            else:
                print("cli-version 需要 --bin / --file / --text 之一", file=sys.stderr)
                return 2
        except (OSError, ValueError, SigningError, UnicodeError) as exc:
            print(f"错误: {exc}", file=sys.stderr)
            return 1
        print(version)
        return 0
    if cmd == "pubkey":
        print(public_key_hex(args.key))
        return 0
    if cmd == "check-key":
        actual = public_key_hex(args.key)
        expected = re.sub(r"\s+", "", args.pubkey_hex or default_pubkey_hex()).lower()
        if actual != expected:
            print(
                f"私钥与内置公钥不一致：私钥 {actual}，内置 {expected}。"
                "需同步更新 tool/update_public_key.hex、Dart、Rust 常量并重签在服清单",
                file=sys.stderr,
            )
            return 1
        print(f"OK 私钥可用，公钥 {actual}")
        return 0
    return 2


if __name__ == "__main__":
    try:
        sys.exit(_cli(sys.argv[1:]))
    except (SigningError, ValueError, TypeError, OSError, json.JSONDecodeError) as exc:
        print(f"错误: {exc}", file=sys.stderr)
        sys.exit(1)
