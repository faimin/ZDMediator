#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 服务查询接口。作为父级时，由解析器自己决定服务的创建、缓存与线程策略。
@protocol ZDMServiceResolving <NSObject>

- (id _Nullable)service:(Protocol *)protocol priority:(NSInteger)priority;
- (id _Nullable)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache;

@end

NS_ASSUME_NONNULL_END
