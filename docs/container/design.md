# 设计说明

## 背景与目的

原有 `ZDMOneForAll` 适合 App 级共享服务，但房间模块如果直接复用同一份注册表，会出现以下问题：

- 不同房间的 Context 和服务实例互相覆盖。
- 房间广播可能触达已经离开的房间。
- 迟到的弱引用清理可能删除新房间刚注册的同一服务。
- 业务只能通过全局入口取服务，难以表达“属于当前会话”的依赖。

因此本分支把服务作用域抽象成普通实例 `ZDMContainer`。房间协调器强持有容器，房间服务通过容器创建和解析；App 级旧调用方仍访问默认容器，避免一次性修改所有消费者。

## 公开能力

`ZDMContainer` 提供以下最小能力：

1. 创建时注入 `ZDMContext`，仅支持主线程使用。
2. 在当前容器注册类服务、工厂服务或手动实例。
3. 按“协议 + priority”解析服务，也可以只读取缓存。
4. 删除服务，或通过类型化广播代理向本容器已经创建的实例广播。
5. 请求失效，并通过 `invalidateWithCompletion:` 得到清理完成通知。
6. 创建时可指定 `parent` 父容器：本地没有注册的服务回退到父容器解析（见下文“父容器回退”）。

服务 priority 只决定解析身份；`broadcastPriority` 单独决定广播顺序。容器内同一实现类注册多个协议时仍共享实例，不同容器的同一实现类各自创建实例。

## 父容器回退

房间服务经常需要 App 级服务。`initWithContext:parent:` 创建的子容器在 `service:priority:` / `serviceWithName:priority:onlyFromCache:` 本地找不到注册时，回退到父容器解析，房间代码不必再直接访问 `ZDMOneForAll`。`ZDMOneForAll.defaultContainer` 可直接作为 App 级父容器。

- 本地优先：子容器注册了同协议服务就不会再看父容器；`removeService:` 之后恢复回退。
- 按“协议 + priority”匹配；priority 为 0 时沿用“取最高已注册 priority”的规则，在父容器内同样生效。
- 回退得到的实例由父容器的工厂创建、缓存和清理，工厂收到的是父容器。子容器失效不会清理它们。
- 只影响服务解析：广播、`removeService:`、失效和 `onlyFromCache:` 之外的状态都只作用于本容器，广播不会穿透到父容器，因此不破坏房间隔离。
- 可多级串联（房间 → 子模块），子容器强持有父容器，父容器不持有子容器，也不能在创建后更换，所以不会成环。
- 父容器失效后回退返回 `nil`。
- 子容器和父容器都只在主线程使用，回退不涉及额外的线程协调。

## 兼容策略

`ZDMOneForAll` 保留原有单例、类方法和宏。它使用私有 `ZDMDefaultContainer` 作为 App 默认容器，保留旧的自动注册、事件分发和历史初始化行为。`ZDMDefaultContainer` 虽然是 `ZDMContainer` 的子类（以便作为 `parent`），但不复用它的注册表、实例缓存和线程策略，继承来的公开接口也全部显式重写：`invalidate` 被忽略，`removeService:priority:` 走旧的移除语义，类型化广播读取默认容器自己的实例缓存。新建的普通 `ZDMContainer` 不会自动扫描或导入 App Mach-O 注册描述，必须由房间显式注册所需服务。

`ZDMBroadcastProxy` 分为两种使用方式：旧代理继续支持 `replaceTargetSet:` 等兼容行为；绑定容器的类型化代理只解析所属容器已初始化的实例，外部不能注入另一容器的目标集合。这样保留旧 API 的可用性，同时阻断房间之间的广播串线。

## 业务边界

框架不引入 UIKit，不知道 `viewDidLoad`、小窗、切房或退房原因。业务协调器负责：

- 为每个房间创建并持有 `ZDMContainer` 和 Context。
- 在页面阶段显式预热需要的服务。
- 在关闭流程中先执行业务层 `willClose` / `didClose`，再调用容器失效。
- 等待 `invalidateWithCompletion:` 完成后，才允许最终释放旧会话并创建依赖清理完成的新会话。

这样可以统一服务基础设施，而不会把房间生命周期策略反向耦合进通用框架。
