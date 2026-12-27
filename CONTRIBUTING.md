# 小令 Tinymand · Contributing

1. Reproduce one small issue with synthetic data. Avoid secrets and personal paths in fixtures and screenshots.
2. Work in the relevant Swift target. Keep user-facing actions clear in English and Simplified Chinese. Update both files under Resources/Localization.
3. Run `xcrun swift test` on macOS. The integration suite binds temporary loopback ports and starts disposable processes.
4. Run `Scripts/package.sh` with full Xcode. A development build shares the real library unless you use a separate macOS account. Do not start it over another copy.
5. Explain the behavior, tests, limitations and any data migration in the pull request. Keep changes focused.

Contributions are offered under the repository's MIT license. Do not upload personal command collections. For private reports, see [SECURITY.md](SECURITY.md).
