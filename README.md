# CLIProxyAPI Updater

手动更新 [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) 的脚本，适用于 macOS + Homebrew 用户。

## 解决的问题

1. **Homebrew 更新慢** - Homebrew 源更新滞后，无法及时获取最新版本
2. **版本号显示为 dev** - 直接 `go build` 编译不会注入版本信息，脚本自动注入正确的版本号、commit 和编译时间
3. **更新后统计数据丢失** - CLIProxyAPI 的使用统计存储在内存中，重启服务会丢失数据。脚本在更新前自动备份，更新后自动恢复

## 依赖

- macOS (Apple Silicon 或 Intel)
- [Homebrew](https://brew.sh/) 及已安装的 cliproxyapi
- Go 1.24+
- Git
- curl

## 安装

```bash
# 下载脚本
curl -o ~/.local/bin/update-cliproxyapi.sh \
  https://raw.githubusercontent.com/harukishiina/cliproxyapi-updater/main/update-cliproxyapi.sh

# 添加执行权限
chmod +x ~/.local/bin/update-cliproxyapi.sh

# 确保 ~/.local/bin 在 PATH 中
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

## 使用

```bash
# 更新到最新版本
update-cliproxyapi.sh update

# 更新到指定版本
update-cliproxyapi.sh update v6.7.0

# 仅编译不安装（适合先测试）
update-cliproxyapi.sh build v6.7.0

# 列出可用版本
update-cliproxyapi.sh list

# 查看当前版本
update-cliproxyapi.sh current
```

## 更新流程

1. 提示输入管理密钥（用于备份/恢复使用统计，留空可跳过）
2. 克隆/更新源码仓库
3. 切换到指定版本（默认最新）
4. 编译并注入版本信息
5. 备份使用统计
6. 停止服务 → 替换二进制 → 启动服务
7. 恢复使用统计
8. 清理临时文件

## 注意事项

- 安装步骤需要 `sudo` 权限（替换 Homebrew 管理的二进制文件）
- 管理密钥是 CLIProxyAPI WebUI 中设置的 `remote-management.secret-key`
- 临时文件存放在 `/tmp/`，不会产生冗余文件

## License

MIT
