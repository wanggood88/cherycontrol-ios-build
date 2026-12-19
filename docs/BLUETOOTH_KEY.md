# 智联车控蓝牙钥匙：实现与接入说明

## 1. 三层概念

本地配置、官方车辆授权、车端认证是三件不同的事。本仓库移除了开发者自建服务器的授权码、配置下发、注册码及设备绑定，不需要联系项目作者开码。本地 JSON 只描述目标和互操作配置，不会生成车钥匙，也不会给无权限账号增加车辆权限。原厂账号认证、合法钥匙材料和车端校验仍必须完成。

## 2. 文件地图

| 文件 | 职责 |
| --- | --- |
| `Core/LocalBLEConfiguration.swift` | 本地配置模型、VIN 校验、按 VIN 的 Keychain 保存和读取；无网络请求 |
| `UI/IngeekVendorView.swift` | 本地 JSON 编辑、保存及两条实现路径的入口 |
| `Core/VehicleBLEMetadata.swift` | 从车辆接口解释原始 BLE ID、名称派生类型及配对类型 |
| `Core/SelfPairing.swift` | 校验原始 ID 与派生广播名一致性，以及 VIN 绑定的配对状态机 |
| `Core/PairCode.swift` | 已确认类型 2 的配对码算法；未知类型和随机分支明确失败 |
| `Core/PairingAttempt.swift`、`PairingWatcher.swift` | 单轮扫描、连接和配对观察，取消时回收连接 |
| `Core/SelfKeyChannel.swift` | 自研 CoreBluetooth 链路、材料读取、握手、加密会话及命令状态 |
| `Core/DigitalKeyService.swift` | 官方账号到本机身份/授权材料的领取适配，不是开发者授权码 |
| `Core/IngeekVendorBridge.swift` | 通过 Objective-C 运行时调用原厂 SDK；不包含厂商库本身 |
| `Core/BroadcastSniffer.swift`、`GATTDump.swift`、`BLETrafficTap.swift` | 诊断和报文观察工具，不等同于车钥匙权限 |
| `sdk/chery-vehicle-sdk/apple-ble` | 帧、材料、密码学组件、CoreBluetooth 适配和原厂事件观察组件 |

## 3. 编译与入口

Xcode 的 App Debug/Release 配置启用 `BLUETOOTH_KEYS_ENABLED`，依赖本地 `CheryBLEKeySDK` 包。系统蓝牙权限用途在 `Config/AppInfo.plist` 中声明。默认不启用持续后台蓝牙模式；后台运行由具体发布者另行评估。iOS 模拟器只能验证编译、界面和离线逻辑，不能验证实车 BLE。

先登录拥有车辆权限的账号并选择车辆，进入蓝牙钥匙本地配置页，粘贴按本车实际信息填写的 JSON。示例见 `examples/ble-local-config.example.json`。保存时校验 VIN、广播名后缀和有效期；配置以 `zhilian.ble.local-config.v1` 命名空间按 VIN 保存，使用 `WhenUnlockedThisDeviceOnly`，不上传、不写入公开示例。

`exp` 是使用者维护的本地配置有效期，单位为 Unix 秒；不是作者签发授权。可选的 `keyId`、`dkFingerprint`、`dkParamKey` 应来自你合法拥有的车辆/官方应用互操作上下文，不要提交自己的实际值。

## 4. 设备标识与配对码

原始六字节 BLE ID 和广播名后缀不是同一个值。对于本实现支持的名称类型 2：对原始六字节做 SHA-256，取前六字节转为十二位十六进制后缀，再与前缀拼接；输入必须能与实际广播匹配。不使用 VIN 直接替代原始 BLE ID。

`PairCode.calculate` 仅接受确认的 `pairCodeType=2`。流程为：对原始六字节 ID 做两次 SHA-256，取第二次摘要前四字节，与厂商广播数据前四字节异或；取结果字节 1、2、3 组成 24 位整数，再对 1,000,000 取余；非零余数小于 100,000 时加 100,000。余数为零属于原实现随机兜底分支，本实现明确失败，不生成猜测码。数据不足、类型未知、原始 ID 与广播名不匹配也不会给出候选。

这不是蓝牙规范中适用于所有设备的通用配对码公式。算法只适用于已确认的车端实现，系统 Numeric Comparison 的计算是另一回事。系统配对成功也不代表数字钥匙认证成功。

## 5. 自研协议路径

`SelfKeyChannel.start` 从准备、扫描、连接、服务发现进入握手。选择同一 VIN 的本机合法授权材料，完成挑战应答、会话密钥派生、报文加解密及 MAC 校验后，才进入已验证会话。帧发送成功、收到通知或系统已配对均不能替代认证成功条件。切车、断开和新一轮连接应清理原连接状态，配对码按本轮目标隔离。

`SelfKeyFlowPolicy`、`SelfPairing` 和相关测试约束常驻状态、配对显示状态、连接状态与材料状态的区别。UI 的操作结果必须区分“提交”“回执”“已验证”，不根据一个按钮点击直接宣布车辆动作成功。

## 6. 官方材料领取

`DigitalKeyService` 使用当前账号和当前车辆构造本机身份及领料请求，调用 SDK 的初始化、状态查询、下载接口。材料保存在本机安全存储。该步骤可能与官方设备/钥匙绑定有关，不是无副作用的查询；只应由车主主动发起，避免自动重复领取。领取材料后仍需单独完成蓝牙会话认证。

## 7. 原厂桥接路径与厂商库

`IngeekVendorBridge` 使用 `NSClassFromString`、selector 和运行时函数适配原厂对象。`loadAndInitialize` 初始化，`connectVehicle` 连接，相关事件和配对观察逻辑判断连接阶段。需由使用者自行取得允许使用和再分发的厂商 SDK，并按其文档接入。仓库不提供 `IngeekDK.framework`、`Ares.framework`、厂商资源包或第三方私钥；未安装厂商库时原厂桥接不可用，自研代码仍可阅读和编译。

已移除某个调试账号的 keyId、设备公钥兜底、个人 VIN 和个人配置服务器地址。通用协议常量不等于个人车辆授权材料。不要把空值替换为别人的测试材料。

## 8. 支持边界

源码包含瑞虎相关接入工作，但不承诺所有年款、平台、车端软件或手机均兼容。iPhone 原厂路径的经验不能直接推广到自研路径或 Apple Watch。实验命令和诊断工具应与常用控车区分，避免在不了解参数含义时自动发送。公开源码不附带任何真实车控验证或第三方库再分发许可。

## 9. 测试与隐私

- `swift test`：App 核心和纯配对算法测试。
- `swift test --package-path sdk/chery-vehicle-sdk/apple-ble`：SDK 离线组件测试。
- Xcode 模拟器 build：仅编译/UI 检查。

诊断可能记录广播、VIN、会话上下文或报文；对外反馈前必须检查脱敏，不要上传原始钥匙、设备私钥、根密钥、官方 token 或领取返回材料。发布者须单独审阅诊断代码和实际发布配置。
