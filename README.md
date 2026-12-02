# MC 崩溃诊断器 v1.1

读 Minecraft **服务端或客户端**日志，直接给中文结论：哪出错了、改哪里、怎么验证。
不用把整段乱码日志发到群里等人回复。

客户端：不带参数双击 `run.bat`，会自动找 `%APPDATA%\.minecraft\logs\latest.log`。

## 能查什么（18 类）

| 类别 | 典型现象 |
|---|---|
| Java 版本不对 | `UnsupportedClassVersionError`、`class file version 65.0` |
| 内存不够 | `OutOfMemoryError: Java heap space`、`GC overhead limit exceeded` |
| 没同意 EULA | `You need to agree to the EULA` |
| 端口被占用 | `FAILED TO BIND TO PORT`、`Address already in use` |
| 模组缺前置 | `Missing or unsupported mandatory dependencies` |
| 模组与加载器不匹配 | `NoSuchMethodError`、`Incompatible mod set` |
| Mixin 注入失败 | `Mixin apply failed`、`Mixin transformation of` |
| 世界/区块损坏 | `Failed to load chunk`、`Chunk file at ... is missing` |
| 文件权限被拒 | `AccessDeniedException`、`Permission denied` |
| 配置文件写错 | `Invalid ... in server.properties` |
| 服务器卡顿 | `Can't keep up! Is the server overloaded` |
| 下载依赖失败 | `UnknownHostException`、`SocketTimeoutException` |
| 插件加载失败 | `Could not load 'plugins/xxx.jar'` |
| 版本不兼容 | `not compatible with this server` |
| 显卡/驱动起不来窗口（客户端） | `GLFW error`、`Failed to create window` |
| LWJGL / 运行库缺失（客户端） | `UnsatisfiedLinkError`、`no lwjgl in java.library.path` |
| mods 里有坏文件（客户端） | `Invalid mod file`、`ZipException` |
| 未分类异常 | 其他 `Exception in thread` |

另外会读 `crash-reports/crash-*.txt`，把 `Description:` 那一行抓出来一起给。

## 怎么用（3 步）

1. 把本目录解压到任意地方（路径别带空格也行）
2. **双击 `run.bat`**，把服务端文件夹拖进窗口，回车——完事
3. 也可以命令行指定：

```powershell
# 指向服务端根目录（自动找 logs\latest.log）
.\mc-crash-doctor.ps1 -ServerPath "D:\我的服务器"

# 或者直接指定日志
.\mc-crash-doctor.ps1 -LogPath "D:\我的服务器\logs\latest.log"

# 输出到文件，方便发给别人
.\mc-crash-doctor.ps1 -ServerPath "D:\我的服务器" -OutFile "D:\诊断报告.txt"
```

`run.bat` 已经处理好「脚本未签名」的提示，不用手动改执行策略。
如果杀毒软件拦 `run.bat`，就直接在 PowerShell 里先执行
`Set-ExecutionPolicy -Scope Process Bypass`，再运行 `mc-crash-doctor.ps1`。

## 输出长什么样

```text
====================================================
 MC 崩溃诊断器 v1.0
====================================================
日志文件   : D:\myserver\logs\latest.log
日志大小   : 7.6 KB / 87 行
服务端类型 : Paper    版本 : 1.21.4    Java : 未知
----------------------------------------------------
【结论】发现致命问题，按下面第 1 条先改

1. [致命] 端口被占用
   证据 · 第 1 行：[12:00:00] [Server thread/ERROR]: **** FAILED TO BIND TO PORT!
   建议 · 25565 已被别的进程占用：先关掉旧服务端进程（任务管理器里找 java.exe），
         或在 server.properties 里换 server-port。
```

退出码：`0` 没致命问题 / `1` 有致命问题 / `2` 路径不对。方便写在你自己的脚本里。

## 老实说的限制

- 它只认**已知的 15 类模式**。没匹配到不等于服务端没问题，只说明不属于这 15 类。
- 不联网、不上传任何东西，日志只在本机读。
- 巨型日志（几十 MB）会慢几秒，属正常。
- 不是万能：模组之间的玄学冲突、自定义插件的 bug，仍然要人看。

## 版本与反馈

- 已验证：6 个构造样本（每类一例）+ 1 份 1.5 MB 真实 Forge 日志。
- 发现问题或想让它多认一类报错，把日志最后 50 行发我，下一版加进去。
