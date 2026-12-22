"""Числовая часть наивного Байеса. Токенизация одинакова для обоих движков."""
from collections import Counter
import json
import math

import numpy as np
import onnxruntime as ort


class OnnxRouter:
    def __init__(self, data, tokenize):
        options = ort.SessionOptions()
        options.intra_op_num_threads = 2
        self.session = ort.InferenceSession(
            data, sess_options=options, providers=["CPUExecutionProvider"]
        )
        meta = self.session.get_modelmeta().custom_metadata_map
        self.words = json.loads(meta["words"])
        self.labels = json.loads(meta["labels"])
        self.tokenize = tokenize

    def predict_proba(self, text):
        counts = Counter(self.tokenize(text))
        # Номер столбца задаёт словарь, сохранённый вместе с весами.
        x = np.array([[counts[w] for w in self.words]], dtype=np.float64)
        probs = self.session.run(["probabilities"], {"counts": x})[0][0]
        return dict(zip(self.labels, probs.tolist(), strict=True))

    def predict(self, text):
        probs = self.predict_proba(text)
        label = max(probs, key=probs.get)
        return label, probs[label]


def export_checked(model, samples):
    import onnx
    from onnx import TensorProto, helper, numpy_helper

    words = sorted(model.vocab)
    labels = list(model.class_counts)
    weights = np.empty((len(words), len(labels)), dtype=np.float64)
    prior = np.empty(len(labels), dtype=np.float64)
    for j, label in enumerate(labels):
        counts = model.word_counts[label]
        total = sum(counts.values()) + model.alpha * len(words)
        # Одно вхождение слова добавляет к оценке класса его логарифм вероятности.
        weights[:, j] = [math.log((counts[w] + model.alpha) / total) for w in words]
        prior[j] = math.log(model.class_counts[label] / model.total_docs)

    graph = helper.make_graph(
        [helper.make_node("MatMul", ["counts", "weights"], ["evidence"]),
         helper.make_node("Add", ["evidence", "prior"], ["scores"]),
         helper.make_node("Softmax", ["scores"], ["probabilities"], axis=1)],
        "document_router",
        [helper.make_tensor_value_info("counts", TensorProto.DOUBLE, [None, len(words)])],
        [helper.make_tensor_value_info("probabilities", TensorProto.DOUBLE,
                                       [None, len(labels)])],
        initializer=[numpy_helper.from_array(weights, "weights"),
                     numpy_helper.from_array(prior, "prior")],
    )
    proto = helper.make_model(graph, ir_version=9,
                              opset_imports=[helper.make_opsetid("", 17)])
    helper.set_model_props(proto, {"words": json.dumps(words), "labels": json.dumps(labels)})
    onnx.checker.check_model(proto)
    data = proto.SerializeToString()
    candidate = OnnxRouter(data, model.tokenize)
    for text in ["", "неизвестноеслово", *samples]:
        expected = model.predict_proba(text)
        actual = candidate.predict_proba(text)
        np.testing.assert_allclose([actual[k] for k in labels],
                                   [expected[k] for k in labels], atol=1e-10, rtol=1e-9)
        if candidate.predict(text)[0] != model.predict(text)[0]:
            raise ValueError("После экспорта изменилась категория")
    return data
