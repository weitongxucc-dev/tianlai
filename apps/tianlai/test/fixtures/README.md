# App Fixture 入口

记录、相册、附件和 AI 的测试优先使用临时目录与合成媒体。新增 fixture 先登记到根 [manifest](../../../test-fixtures/manifest.yaml)，并在测试名称中写明行为和版本。

真实照片、录音、视频、模型 Key 和个人数据库禁止放入此目录。需要小米 15 验证时使用 `integration_test/fixtures/` 的隔离资料，并在验证记录中写入设备与 APK 指纹。
