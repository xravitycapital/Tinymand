# 小令 Tinymand · Reporting a security or privacy issue

Please send a minimal, synthetic example to **xravityai@outlook.com**. Include the app version, macOS version, impact and steps to reproduce. Please keep private data and credentials out of your report. Do not post sensitive issues or real catalogs in public GitHub issues.

## Trust model

- Tools run as the currently logged-in user. Their dependencies can read files, modify data or access the network. Review the source and its dependencies.
- File fingerprints and script warnings help notice changes. They do not isolate a script or certify its behavior.
- A toolkit digest detects inconsistent contents. It does not authenticate the sender. Review each script before use.
- Approval and script execution are separate actions. Discovery, an incoming toolkit or an external registration must never run code by themselves.
- Never use a production data folder for tests. Use temporary fixtures and disposable local services.

## 安全反馈

请将影响、版本、复现步骤和虚构示例发给 **xravityai@outlook.com**。不要附个人脚本、资料库、密钥、签名证书或聊天记录。涉及安全或隐私的问题不要先贴到公开 Issue。
