# Old APK Optimizer

自动优化老旧 Android APK，让 10 多年前的游戏在现代手机上更容易安装。

特别适合 **2012 ~ 2016 年的 Unity 游戏**（Mono 时代）。

## 功能

- 自动提高 `minSdkVersion` 和 `targetSdkVersion`
- 移除已废弃的 `installLocation="preferExternal"`
- 添加现代兼容属性：
  - `android:extractNativeLibs="true"`
  - `android:usesCleartextTraffic="true"`
  - `android:requestLegacyExternalStorage="true"`
  - Activity 自动添加 `android:exported="true"`
- 重新对齐（zipalign）+ 签名

## 环境要求

需要安装以下工具：

### Ubuntu / Debian / Kali
```bash
sudo apt update
sudo apt install -y apktool zipalign apksigner android-sdk-build-tools openjdk-17-jdk python3
```

### macOS
```bash
brew install apktool
# 还需要 Android SDK build-tools（包含 zipalign 和 apksigner）
```

### Windows
推荐使用 **WSL2**（Ubuntu），然后按照上面 Ubuntu 的方式安装。

## 使用方法

```bash
# 给脚本添加执行权限
chmod +x optimize_old_apk.sh

# 基本用法
./optimize_old_apk.sh 你的老游戏.apk

# 自定义 SDK 版本
./optimize_old_apk.sh 你的老游戏.apk --min-sdk 21 --target-sdk 30

# 指定输出目录
./optimize_old_apk.sh 你的老游戏.apk -o ./output

# 保留临时文件（方便调试）
./optimize_old_apk.sh 你的老游戏.apk --keep-temp
```

优化完成后会生成 `原文件名_optimized.apk`。

## 安装优化后的 APK

1. **普通安装**（大部分情况直接可以）
2. 如果提示「此应用为旧版 Android 构建」或安装失败，用电脑执行：

```bash
adb install --bypass-low-target-sdk-block 你的游戏_optimized.apk
```

## 常见问题

### 1. 安装时提示 `INSTALL_FAILED_NO_MATCHING_ABIS`
说明你的手机是**纯 64 位**，而这个老游戏只有 32 位（armeabi-v7a）原生库。

这种情况本工具**无法解决**，因为缺少 64 位的 `.so` 文件。可选方案：
- 换一台仍支持 32 位的手机
- 使用支持 32 位的模拟器（雷电、夜神等）

### 2. 安装成功但运行黑屏 / 闪退
老 Unity（尤其是 Unity 4.x + Mono）在新系统上可能存在运行时兼容问题，属于引擎本身限制，不是打包问题。

### 3. 签名问题
本工具使用临时自签名证书。如果手机上已经安装过原版（不同签名），需要先卸载再安装。

## 示例

```bash
./optimize_old_apk.sh Recoil_Witch_HASAMI_1.7.apk --target-sdk 28
# 输出: Recoil_Witch_HASAMI_1.7_optimized.apk
```

## 免责声明

- 本工具仅用于个人学习与兼容性测试
- 请勿用于破解、二次分发受版权保护的商业游戏
- 使用本工具产生的任何后果由使用者自行承担

## License

MIT License
