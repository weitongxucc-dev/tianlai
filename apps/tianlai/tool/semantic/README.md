# Preview 41 本机中文句向量

模型来自 [北京智源人工智能研究院 BAAI/bge-small-zh-v1.5](https://huggingface.co/BAAI/bge-small-zh-v1.5)，模型卡标注 MIT。源权重的 [SHA-256](https://huggingface.co/BAAI/bge-small-zh-v1.5/blob/main/model.safetensors) 与本机缓存一致。保留[上游项目的版权和许可原文](https://github.com/FlagOpen/FlagEmbedding/blob/master/LICENSE)于 [LICENSE-BGE.txt](LICENSE-BGE.txt)。分发模型时请随包附上许可和版权声明。

## 复现

脚本只读本地模型文件和固定合成题集。将同一版本的 `model.safetensors`、`config.json`、`tokenizer.json` 放在同一目录，导出脚本会逐个核对 SHA-256。以下命令从 Flutter 工程根目录执行。

```powershell
python tool/semantic/export_bge.py D:/models/bge-small-zh-v1.5
python tool/semantic/evaluate_bge.py D:/天籁之声/体验包/bge41-eval.json
```

实测环境为 Windows x64，Python 3.12，torch 2.15.0 CPU，transformers 5.23.0，tokenizers 0.23.3，safetensors 0.8.0，numpy 2.5.5，onnx 1.23.2，onnxruntime 1.32.0，onnxscript 0.7.2。Windows 的 ONNX Runtime 需要可用的 Microsoft VC++ x64 运行库。本机使用 `os.add_dll_directory` 在 Python 进程内指定现有运行库目录。

## 产物和约定

导出写入 `android/app/src/uitest/assets/semantic/`。仅使用标准 BERT 和本地权重。模型输出末层第一个词元的 512 维向量并做 L2 归一化，不使用池化层。使用 ONNX opset 17，MatMul 与 Gather 采用 ONNX Runtime 动态量化配置，QInt8、per_channel 和 reduce_range。后者限制权重取值范围，导出时对比浮点参考输出并校验不同批次、句长和补齐掩码。

- `bge.onnx` 共 23,992,127 字节，SHA-256 为 `bb6b52cdaec6ee2d192f14a22da6956ad8457a7c2849b727ef82433e434b3067`。
- `vocab.txt` UTF-8 共 21,128 行，行号从零起算即词元编号，SHA-256 为 `45bbac6b341c319adc98a532532882e91a9cefc0329aa57bac9ae761c27b291c`。
- BERT WordPiece 保留大小写，清理控制字符并分隔中文字符和标点。单句最多 128 个词元，包括开头 [CLS] 101、结尾 [SEP] 102。未知词 100，补齐 0。
- 输入 `input_ids`、`attention_mask`、`token_type_ids` 均为 int64 [batch,length]。有效位置掩码为 1，补齐为 0，单句类型全为 0。输出 `embeddings` 为 float32 [batch,512]。

## 固定题集

从 `test/fixtures/memory_paraphrases.dart` 原样读取 100 条事实、40 条干扰记录和 220 个问题。逐句推理，不加前缀，不用题目建索引。按归一化向量点积取前六名，JSON 记录编号从 0 开始，缺少答案时 expected 为 -1。评测时应使用合成资料，不要将私人资料加入夹具。

本机 CPU 实测原词首位 100/100，自由改写首位 75/100、前五 98/100。20 道无答案题的首位相似度范围为 0.357 至 0.647，和有答案改写题的 0.489 至 0.762 存在重叠。评测只衡量候选排序，不能据此确认事实、推断授权或承诺手机端速度。

## Preview 41 应用回放

在 apps/tianlai 下执行，使用合成文本。应用构建只需 Android uitest 下的资源，无需 Python。运行回放需要 Python 的 numpy、tokenizers、onnxruntime。Windows 若缺少本地运行库，可用 ORT_LIB 指向已安装的运行库目录。

```powershell
$env:TIANLAI_SEMANTIC_VECTORS = Join-Path $env:TEMP 'tianlai-41-fixture.json'
python tool/semantic/replay_vectors.py
flutter test --no-pub --reporter expanded test/semantic_memory_test.dart
```

Python 在电脑端使用相同量化权重，以每批最多 16 条记忆、单条问题生成向量。Flutter 回放将向量送入正式排序及本机回答流程，使用临时 SQLite、真实保存和确认。Kotlin 独立使用桌面 JVM 验过分词和向量输出。未测 Android 设备实际速度。批次、运行库版本及查找门槛会影响结果。

| 题集 | 有查找候选 | 正确来源排第一 | 正确来源在前五 | 对话给出正确来源 | 对话给出其他来源 | 对话直接核对成功 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 原词 100 | 100 | 100 | 100 | 89 | 0 | 2 |
| 自由改写 100 | 93 | 75 | 91 | 30 | 0 | 1 |
| 无关 20 | 9 | — | — | — | 0 | 0 |
| 独立口语 20 | 20 | 20 | 20 | 20 | 0 | 0 |
| 同主题无答案 20 | 20 | — | — | — | 16 | 0 |

首三组共用 140 条事实和干扰记录，曾用于调整界限。末两组用另外 20 条合成事实，每条分别问已记下和未记下的细节。对话正确来源包含直接核对成功的记录。每行的其余来源只显示可展开的提示。没有正确答案时，即使打开原文能看到同主题信息，也算作未解决，不能当作答对。

查找门槛为首位至少 0.50，保留与首位相差最多 0.15 且至少 0.45 的前五条。对话线索要求首位至少 0.60 并领先第二名至少 0.10，只有一条时至少 0.70。界限只适用于本次模型与合成回放。查找与对话的未知问题筛除仍需改进。
