# Review 清单

## API 和边界

- [ ] `ZDMContainer` 通过公开 umbrella header `ZDMediator.h` 导出。
- [ ] 普通容器没有隐式读取 App 默认容器或 Mach-O 全局注册。
- [ ] 父容器回退只作用于服务解析：广播、移除和失效不穿透到父容器，本地注册优先于父容器。
- [ ] `ZDMDefaultContainer` 只用于兼容 `ZDMOneForAll`，没有改变旧宏的入口。
- [ ] `broadcastPriority` 与服务解析 priority 分离。
- [ ] Swift 导入名称稳定，`register`、`service`、`invalidate(completion:)` 可用。

## 作用域隔离

- [ ] 两个容器注册相同协议和实现类时实例不同，Context 分别指向各自会话。
- [ ] 同一容器内同一实现类的多协议别名仍共享实例。
- [ ] A 容器失效后，B 容器的注册表、缓存、广播和 Context 不受影响。
- [ ] 旧容器代理和迟到弱引用回调不能删除新容器实例。

## 工厂、重入和替换

- [ ] 工厂收到所属容器和 Context，而不是从全局入口取房间状态。
- [ ] 工厂返回 `nil`、循环依赖、setup 重入和创建中失效均不会发布半初始化对象。
- [ ] 新注册接管旧工厂结果时，旧结果不会清理当前实例。
- [ ] 普通容器按缓存项身份清理整组弱别名，保留同类工厂；App 默认容器按注册 token 排除过期回调。
- [ ] 默认容器同类工厂并发请求只创建一次，循环依赖不会互等，失败后可重试，子类结果按注册类缓存。
- [ ] 普通容器失效后，即使外部仍持有服务实例，旧服务代理也停止转发。
- [ ] 实例去重使用指针身份，不能依赖 `isEqual:`。

## 广播和失效

- [ ] 类型化代理只访问所属容器已初始化实例。
- [ ] 类型化代理的能力查询与实际投递一致，跳过同名但签名不同的方法。
- [ ] `replaceTargetSet:` 的旧行为只对 App 代理有效。
- [ ] 广播顺序遵守 broadcast priority 和注册顺序。
- [ ] 广播中调用 invalidate 会停止后续目标，但允许当前回调返回。
- [ ] 重复 invalidate 不重复 dispose；所有 completion 都执行一次。
- [ ] `zdm_willDispose` 不在锁内执行，且同一实例只执行一次。
- [ ] 没有显式 invalidate 时，析构兜底仍能清理；显式失效后不会再次清理。

## 执行环境和验证

- [ ] 容器公开 API 只在主线程执行，错误线程访问有诊断和安全拒绝。
- [ ] 后台线程的弱引用释放和容器析构，其清理都切回主队列。
- [ ] Objective-C 容器隔离、广播、失效、兼容测试均加入 Example 测试 target。
- [ ] Swift import 测试覆盖工厂 Context 和 completion。
- [ ] Debug / Release 测试、SPM 构建、各平台 Package 构建和 CocoaPods quick lint 有可复现记录。
