"""Emit synthetic vectors for the local Flutter replay. No user input or data."""
import os
from pathlib import Path
if os.name == 'nt' and os.environ.get('ORT_LIB'):
    runtime = os.add_dll_directory(os.environ['ORT_LIB'])
from evaluate_bge import APP, ASSETS, fixture
import numpy as np
import onnxruntime as ort
from tokenizers import BertWordPieceTokenizer
import json

tokenizer = BertWordPieceTokenizer(str(ASSETS / 'vocab.txt'), lowercase=False)
tokenizer.enable_truncation(128)
tokenizer.enable_padding()
options = ort.SessionOptions()
options.intra_op_num_threads = 2
model = ort.InferenceSession(str(ASSETS / 'bge.onnx'), options, providers=['CPUExecutionProvider'])
docs, queries = fixture()
vectors = {}

def batch(texts):
    rows = tokenizer.encode_batch(texts)
    inputs = {name:np.asarray([getattr(row, key) for row in rows], dtype=np.int64)
              for name,key in [('input_ids','ids'),('attention_mask','attention_mask'),('token_type_ids','type_ids')]}
    out = model.run(None,inputs)[0]
    assert out.shape == (len(texts),512)
    for text, v in zip(texts,out):
        vectors[text] = v.tolist()

docs.reverse()
for i in range(0,len(docs),16):
    batch(docs[i:i+16])
for query,_,_ in queries:
    batch([query])
holdout = json.loads((APP / 'test/fixtures/semantic_holdout.json').read_text(encoding='utf8'))
facts = [row['fact'] for row in reversed(holdout)]
for i in range(0, len(facts), 16):
    batch(facts[i:i+16])
for row in holdout:
    batch([row['question']])
    batch([row['absent']])
Path(os.environ['TIANLAI_SEMANTIC_VECTORS']).write_text(json.dumps(vectors,ensure_ascii=False,allow_nan=False),encoding='utf8')
print(len(vectors),'fixture vectors')
