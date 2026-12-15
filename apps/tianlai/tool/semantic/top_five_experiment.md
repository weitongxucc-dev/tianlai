# BGE 与 MiniLM 的前五条重排

从应用目录运行。BGE 使用现有的 `android/app/src/uitest/assets/semantic` 本机资源。MiniLM 使用 Preview 43 缓存的 [官方 INT8 ONNX 和分词器](https://huggingface.co/cross-encoder/mmarco-mMiniLMv2-L12-H384-v1/tree/main)，权重继续存放在临时目录。脚本在加载 MiniLM 前核对两个文件的 SHA-256。

```powershell
$rerankDir = Join-Path $env:TEMP 'tianlai-reranker43'
python tool/semantic/evaluate_top_five.py --model (Join-Path $rerankDir 'model-mirror.onnx') --tokenizer (Join-Path $rerankDir 'tokenizer-mirror.json')
python tool/semantic/test_evaluate_top_five.py -v
```

需要本地 Python 3.12、NumPy、ONNX Runtime 和 tokenizers。Windows 上需要已可用的 Microsoft VC++ x64 运行库。开发机用了现有运行库，通过 `os.add_dll_directory` 加入当前 Python 进程。评测扫描固定合成题集与独立留出题。固定题的候选库有 140 条，独立留出题在该库中另加入 20 条独立事实。

BGE 按余弦相似度取得前五条。MiniLM 给这五条逐一评分。将两组名次各代入 `1 / (5 + 名次)` 后相加，分数相同沿用 BGE 次序。两路排序权重相同。全部五条均保留为可点开核对的线索。

另外模拟直接使用首条原文作答。BGE 基准要求余弦相似度至少 0.55，双阈值要求同时满足该值和 MiniLM 原始分数至少 0。使用已有阈值，未在独立题上调参。`BGE order + both cutoffs` 保留原次序并加同一组阈值，可看出变化来自排序还是阈值。

| 合成题组 | 首位正确，BGE → 融合 | 前五找到正确原文 | 正确依据通过阈值，BGE → 融合 | 错误依据通过阈值，BGE → 融合 |
|---|---:|---:|---:|---:|
| 固定原词 | 100/100 → 100/100 | 100/100 | 100 → 100 | 0 → 0 |
| 固定改写 | 75/100 → 82/100 | 98/100 | 61 → 28 | 10 → 0 |
| 固定无关 | — | — | — | 5/20 → 0/20 |
| 独立正例 | 20/20 → 20/20 | 20/20 | 20 → 11 | 0 → 0 |
| 独立近似无答案 | — | — | — | 20/20 → 4/20 |

独立近似无答案题仍有 19/20 道把已知近似原文排到首位。该原文可以显示为待核对的记录。仅凭两模型阈值断言答案，会保留错误并丢掉正确线索。固定改写使用同一双阈值时，重排让可作答的正确原文从 27 条增到 28 条，独立题的双阈值结果在两种排序下相同。PC CPU 的重排阶段平均每问约 58–113 毫秒，含五对分词与推理。
