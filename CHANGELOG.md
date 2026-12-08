# CHANGELOG

## Unreleased

- 最低部署目标提升到 iOS 15（podspec、Package.swift 与 Example 工程）。
- 新增 `ZDMContainer` 独立服务作用域，支持独立 Context、服务注册、工厂、缓存、广播和失效清理。
- 保留 `ZDMOneForAll` 作为 App 默认容器兼容入口，旧宏和类方法继续可用。
- 新容器仅支持主线程：错误线程访问在 Debug 断言、Release 安全拒绝；弱引用释放和析构兜底清理统一切回主队列。
- 增加类型化 scoped broadcast proxy、invalidate completion，以及工厂重入和析构兜底处理。
- 新增父容器回退：`initWithContext:parent:`创建子容器，本地未注册的服务回退到父容器解析；新增 `+[ZDMOneForAll defaultContainer]` 作为 App 级父容器。
- 补充 `ZDMProxy`、`ZDMInvocation`、App 默认容器（事件、分发、Mach-O 注册、移除）和容器注册/父容器的测试，核心 `ZDMContainer.m` 行覆盖率 100%。
- 增加容器隔离、广播、失效、弱注册替换、App 默认容器兼容和 Swift import 测试。
- 修复容器 review 发现的问题：类型化广播支持协议类方法、同类别名接管共享缓存及弱引用别名清理、延迟清理与重新注册、活动退出后失效、默认容器忽略公开注册的工厂；默认容器工厂重入同一个类时按循环依赖返回 nil。
- 默认容器不再与普通容器共享注册表、实例缓存和线程策略，继承来的公开接口均显式重写（`invalidate` 对默认容器无效）。
- 增加 `docs/container` 设计、架构和 review 清单；当前仅同步到 `feature/container`，尚未发布新版本。

## 0.5.0

- 修复弱引用服务重新注册后，旧实例释放可能移除新服务的问题
- 优化手动注册的并发一致性，确保服务元数据、生命周期与实例缓存同步提交

## 0.4.6

- 修复`ZDMProxy`中`target`为`nil`时的崩溃

## 0.4.5

- 修复 `forwardInvocation:` 中因返回值缓冲区大小不匹配导致的 `EXC_BREAKPOINT` 崩溃
- 新增 `doesNotRecognizeSelector:` 的 DEBUG 日志输出
- 新增`CI`

## 0.4.4

- 新增从缓存直接读取实例的方法，不触发自动创建
- 新增宏 `ZDMGetServiceFromCache` / `ZDMGetServiceFromCacheWithPriority`

## 0.4.3.1

- 关闭优先级容错处理日志

## 0.4.3

- 统一`Log`前缀
- Fix `Xcode26`编译器把`static`常量`trim`掉的问题

## 0.4.2

- 事件分发时支持通过`zdm_priority`指定优先级

## 0.4.1

- bug fix:
  - 注册信息变更后未同步到`proxy`的问题
  - `proxy`被多次初始化的问题
  - `proxy`内部消息分发的`unrecognized selector`问题

## 0.4.0

- 调整代码结构
- 支持更多事件分发机制：`dispatch`、`proxy`
- bug fix

## 0.3.4

- 添加泛型支持，提升`Swift`中的使用体验

## 0.3.3

- 兼容`macho`中设置协议全是类方法但实际并不是的异常情况

## 0.3.2

- 支持禁用断言
- 添加`macOS`的支持
- 支持`Swift Package Manager`


## 0.3.1

- 优化宏接口的命名


## 0.3.0

- 优化数据结构
- 一对N整合到一个类中处理


## 0.2.1

- 派发方法支持返回值


## 0.2.0

- 添加对类方法的支持
- 通过`Proxy`解决方法不识别的`unrecognized selector`问题


## 0.1.2

- 加锁处理，避免线程安全问题


## 0.0.4

- 支持一对多分发
