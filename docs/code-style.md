# ZDMediator 代码风格规范

本规范记录项目维护者要求的代码风格，适用于整个仓库的新增和修改代码，包括框架源码、Example 和测试。AI 每次编写或修改代码前必须阅读本规范，并在完成后进行自检。仓库根目录的 `AGENTS.md` 是本规范的 AI 入口。

## 风格基线

- 以 `0.5.0` 标签及之前的代码为基线，优先参考相同职责的旧实现。
- 推荐参考 `Sources/Classes/Public/ZDMOneForAll.h`、`Sources/Classes/Private/ZDMServiceItem.m` 和 `Sources/Classes/Private/ZDMOneForAll+Private.h` 在 `0.5.0` 中的版本。
- 当前相邻代码与旧风格不一致时，按本规范整理本次涉及的代码；不要将后续新增的压缩写法当作风格基线。
- 风格调整保持 API、执行顺序、所有权、线程语义和运行行为不变。

## 缩进与空行

- 使用四个空格缩进，不使用 Tab，不保留行尾空格，文件末尾保留换行。
- 左大括号跟随声明或控制语句，右大括号独占一行；`else`、`@catch` 和 `@finally` 跟随前一个右大括号。
- 方法、block 和控制流的主体展开为多行，不把多个语句压在同一行。
- `if`、`else`、`for`、`while` 等控制流即使只有一条语句，也保留大括号。
- 方法之间空一行；`@interface`、`@implementation`、`@protocol` 与成员之间，以及成员与 `@end` 之间留空行。
- 用空行区分准备数据、执行操作和处理结果等逻辑阶段，避免连续空行或机械地给每条语句加空行。

```objc
- (BOOL)removeService:(Protocol *)serviceProtocol priority:(NSInteger)priority {
    if (!serviceProtocol) {
        return NO;
    }

    NSString *serviceName = NSStringFromProtocol(serviceProtocol);
    return [self removeServiceWithName:serviceName priority:priority];
}
```

以上片段仅示意排版，不要求新增示例中的方法。

## Objective-C 声明与调用

- 短方法签名和短调用可以保持一行；参数较多或需要拆行时，每个后续 selector 单独一行，冒号与第一个 selector 的冒号对齐。
- 保持既有指针排版：`NSString *serviceName`、`id<ZDMCommonProtocol>`、`NSString * _Nullable`。
- 属性使用既有的修饰符顺序，例如 `(nonatomic, strong, nullable)`、`(nonatomic, copy)`、`(nonatomic, assign)`；按实际所有权选择修饰符。
- 公开头文件沿用 `NS_ASSUME_NONNULL_BEGIN` / `NS_ASSUME_NONNULL_END` 和显式可空标注；保留已有泛型及 Swift 导入名称。
- 保持已有 import 分组和顺序，不为整理风格重排整个文件。

```objc
- (void)manualRegisterService:(Protocol *)serviceProtocol
                     priority:(NSInteger)priority
                  implementer:(id)object
                    weakStore:(BOOL)weakStore;
```

```objc
[container manualRegisterService:serviceProtocol
                        priority:priority
                     implementer:object
                       weakStore:NO];
```

## 命名与组织

- 框架类型沿用 `ZDM` 前缀；现有 Example、测试和工具类保持各自既有命名。
- 方法名和变量名表达职责，沿用相邻实现中的术语，不引入无必要的缩写或新命名体系。
- 私有方法、分类方法、辅助函数沿用对应文件已有的 `_`、`zdm_` 或 `zdm` 命名方式，不为风格调整批量重命名。
- 使用 `#pragma mark -` 按职责组织初始化、公开方法、内部方法、属性访问等分区；已有 `#pragma mark Set` / `#pragma mark Get` 子分区继续沿用。
- 分区数量与文件规模匹配，避免重复分区或为每个方法单独建分区。
- 类型明确时可以沿用 `__auto_type`；需要说明协议、泛型或所有权时保留显式类型。
- 集合创建沿用相邻代码已经使用的写法，不为统一表面形式替换全部 `new`、`alloc/init` 或 `mutableCopy`。

## Block、异常处理与宏

- Block 主体正常缩进并逐条换行，保持捕获变量和弱强引用处理的既有写法。
- `@try`、`@catch` 和 `@finally` 的主体展开为多行，明确保留异常处理及资源清理边界。
- 文件作用域的注册宏保持顶格，各次注册独占一行。
- 自动格式化后检查注册宏是否被错误地逐行增加缩进，检查 block 主体和方法参数是否仍然对齐。
- 不为满足格式化工具而给宏添加分号、改变宏定义或调整预处理条件。

```objc
dispatch_once(&onceToken, ^{
    instance = [[super allocWithZone:NULL] init];
});
```

```objc
@try {
    [self performOperation];
} @finally {
    [self finishOperation];
}
```

## 注释与文件头

- 保留已有文件头，不编造作者、创建日期或版权信息。
- 公开 API 文档沿用 `///`、参数说明和现有中英文表达习惯；更新接口时同步相关文档。
- 注释用于解释必要的约束、原因和边界，避免重复描述代码已经清楚表达的操作。
- 不因风格整理批量翻译、改写已有注释，或添加无必要的行尾说明。

## Swift 与测试

- Swift 沿用 `Example/Tests/Tests/Test.swift` 在 `0.5.0` 中的简单结构和四空格缩进。
- 保持现有 `@Test func ...` 写法；不要仅为格式化拆开测试属性与函数声明。
- 初始化器、函数和闭包主体展开为多行；保留现有访问控制、属性标注和桥接声明。
- 不添加无必要的 `MARK`、`Nested Types`、`Properties` 或 `Functions` 分区。
- 测试夹具与测试用例同样遵守方法间空行、控制流大括号和多行排版要求。
- 风格调整不得改变断言、测试数据、等待顺序、条件编译或清理行为。

## AI 修改流程与自检

1. 修改前阅读根目录 `AGENTS.md`、本规范，以及目标目录下适用的额外指令。
2. 查看目标文件和 `0.5.0` 中的同类实现，确认命名、排版与组织方式。
3. 只修改任务涉及的代码，沿用已有项目写法，不套用 AI 或格式化工具的默认风格。
4. 检查最终 diff：缩进、空行、方法对齐、block、注册宏、分区和注释是否符合本规范。
5. 风格整理时核对 API、逻辑、执行顺序和所有权没有被顺带修改。
6. 运行 `rtk git diff --check`；代码修改按影响范围执行相应构建或测试，仅修改文档时无需运行代码测试。
7. 如有检查未通过或无法执行，在交付说明中如实报告，不宣称未经验证的结果。
