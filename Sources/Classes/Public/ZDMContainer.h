#import "ZDMServiceContainer.h"

NS_ASSUME_NONNULL_BEGIN

/// 独立服务作用域。所有公开操作都必须在主线程调用。
@interface ZDMContainer : NSObject <ZDMServiceContainer>

- (instancetype)initWithContext:(ZDMContext * _Nullable)context;

/// 子容器本地找不到服务时，按“协议 + priority”回退到父容器解析。
///
/// - 本地注册会遮蔽父容器中同协议的服务；回退只用于本地没有该协议（或指定 priority）的注册。
/// - 回退得到的服务由父容器创建、缓存和清理，子容器失效不会影响它们。
/// - 广播、`removeService:` 和失效都只作用于本容器，不会穿透到父容器。
/// - 子容器强持有父容器，父容器不持有子容器；父容器不能在创建之后更换。
/// - 子容器在主线程调用父级查询接口，不切换线程。
- (instancetype)initWithContext:(ZDMContext * _Nullable)context
                         parent:(id<ZDMServiceResolving> _Nullable)parent NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong, readonly, nullable) ZDMContext *context;

/// 本地解析失败时回退使用的父容器。
@property (nonatomic, strong, readonly, nullable) id<ZDMServiceResolving> parent;

@property (nonatomic, assign, readonly, getter=isInvalidated) BOOL invalidated;

#pragma mark - Invalidate

/// 立即拒绝新访问；完成回调可能在当前活动广播/工厂退出后执行。
- (void)invalidate;

- (void)invalidateWithCompletion:(dispatch_block_t _Nullable)completion NS_SWIFT_NAME(invalidate(completion:));

@end

NS_ASSUME_NONNULL_END
