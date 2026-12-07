# ZDMediator 项目内源码

基线：原正式 ZDMediator 仓库提交 `70db241`，版本 0.5.0，保留 MIT LICENSE。

本 `feature/container` 分支已同步 NightParty `feat/zdmediator-room-container` 中与框架相关的改动，包括 `ZDMContainer` 独立作用域、legacy 默认容器、类型化广播、失效清理、Example 回归测试和 review 文档。未同步 LM/NP 房间业务代码，也没有修改远端配置、发布版本或推送分支。

目标是让其他维护者可以在本仓库独立 review 框架实现和测试；`feature/container` 的提交不代表 CocoaPods、SPM 或 GitHub release 已发布新版本。
