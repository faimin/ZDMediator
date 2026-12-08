#import "ZDMBroadcastProxy.h"
@class ZDMContainer;

NS_ASSUME_NONNULL_BEGIN

@interface ZDMBroadcastProxy (Container)

/// 代理弱引用所属容器，协议签名单独保存以支持失效后的安全空调用。
- (instancetype)initWithContainer:(ZDMContainer *)container protocol:(Protocol * _Nullable)protocol;

@end

NS_ASSUME_NONNULL_END
