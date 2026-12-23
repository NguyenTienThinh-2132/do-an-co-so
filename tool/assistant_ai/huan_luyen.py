"""Huấn luyện bộ hiểu ý định của FinAI: TF-IDF + Logistic Regression.

Chạy: python tool/assistant_ai/huan_luyen.py
Cần: pip install scikit-learn numpy
Kết quả ghi vào lib/features/assistant/finai_ai/trong_so.dart và ket_qua.md.
"""
import base64, itertools, json, math, random, re, unicodedata
from collections import Counter
from pathlib import Path
import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import classification_report, confusion_matrix, f1_score
from sklearn.model_selection import GroupKFold

HERE = Path(__file__).parent
SLANG = json.loads((HERE / 'viet_tat.json').read_text('utf-8'))

def plain(text):
    text = unicodedata.normalize('NFD', text.lower()).replace('đ', 'd')
    return ''.join(c for c in text if unicodedata.category(c) != 'Mn')

def normalize(text):
    """Phải giống hệt BoHieuYDinh.normalize trong finai_ai.dart."""
    s = plain(text)
    s = re.sub(r'\d[\d.,]*\s*(?:trieu|tr|cu)\s*\d*(?![a-z])', ' sotien ', s)
    s = re.sub(r'\d[\d.,]*\s*(?:k|nghin|ngan|canh|dong|vnd|d)(?![a-z])', ' sotien ', s)
    s = re.sub(r'\d{1,3}(?:[.,]\d{3})+', ' sotien ', s)
    s = re.sub(r'\d{1,2}\s*(?:h|gio|:)\s*\d{0,2}(?![a-z0-9])', ' giogiac ', s)
    s = re.sub(r'\d+', ' so ', s)
    words = re.sub(r'[^a-z]+', ' ', s).split()
    return ' '.join(SLANG.get(w, w) for w in words)

def features(text):
    words = normalize(text).split()
    out = ['w:' + w for w in words] + [f'w:{a} {b}' for a, b in zip(words, words[1:])]
    for w in words:
        p = f' {w} '
        for n in (3, 4):
            out += ['c:' + p[i:i + n] for i in range(len(p) - n + 1)]
    return Counter(out)

def expand(template, limit, rng):
    parts = re.split(r'\{([^}]*)\}', template)
    choices = [p.split('/') if i % 2 else [p] for i, p in enumerate(parts)]
    combos = list(itertools.product(*choices))
    rng.shuffle(combos)
    return [' '.join(''.join(c).split()) for c in combos[:limit]]

def load():
    rng = random.Random(7)
    texts, labels, groups = [], [], []
    for g, line in enumerate((HERE / 'du_lieu_mau.txt').read_text('utf-8').splitlines()):
        if not line.strip() or line.startswith('#'): continue
        label, template = (p.strip() for p in line.split('|', 1))
        for text in expand(template, 14, rng):
            texts.append(text); labels.append(label); groups.append(g)
    return texts, np.array(labels), np.array(groups)

class Model:
    def fit(self, texts, labels, C=8.0):
        docs = [features(t) for t in texts]
        df = Counter(f for d in docs for f in d)
        # Đặc trưng xuất hiện một lần thường là nhiễu.
        self.vocab = {f: i for i, f in enumerate(sorted(f for f, n in df.items() if n > 1))}
        self.idf = np.array([math.log((1 + len(docs)) / (1 + df[f])) + 1 for f in self.vocab])
        self.lr = LogisticRegression(C=C, max_iter=3000, class_weight='balanced')
        self.lr.fit(self.matrix(docs), labels)
        return self
    def matrix(self, docs):
        x = np.zeros((len(docs), len(self.vocab)))
        for r, d in enumerate(docs):
            for f, n in d.items():
                if f in self.vocab: x[r, self.vocab[f]] = n * self.idf[self.vocab[f]]
        norm = np.linalg.norm(x, axis=1, keepdims=True)
        return x / np.where(norm == 0, 1, norm)
    def proba(self, texts): return self.lr.predict_proba(self.matrix([features(t) for t in texts]))
    def predict(self, texts): return self.lr.classes_[self.proba(texts).argmax(1)]

def export(model, path):
    w = model.lr.coef_; b = model.lr.intercept_
    # Nhân sẵn idf rồi nén mỗi trọng số còn 1 byte.
    scale = np.abs(w).max() / 127
    q = np.round(w / scale).astype(np.int8)
    keep = np.abs(q).max(axis=0) > 0
    vocab = [f for f, k in zip(model.vocab, keep) if k]
    data = {'classes': model.lr.classes_.tolist(), 'bias': [round(float(v), 5) for v in b],
            'scale': float(scale), 'vocab': '\n'.join(vocab),
            'idf': [round(float(v), 3) for v in model.idf[keep]]}
    raw = json.dumps(data, ensure_ascii=False, separators=(',', ':'))
    path.write_text(
        '// Sinh tự động bởi tool/assistant_ai/huan_luyen.py. Không sửa tay.\n'
        '// ignore_for_file: lines_longer_than_80_chars\n'
        f"const intentModelJson = r'''{raw}''';\n"
        f"const slangJson = r'''{json.dumps(SLANG, ensure_ascii=False, separators=(',', ':'))}''';\n"
        f"const intentWeightsBase64 = '{base64.b64encode(q[:, keep].tobytes()).decode()}';\n", 'utf-8')
    return len(vocab), path.stat().st_size

if __name__ == '__main__':
    texts, y, groups = load()
    rows = [l.split('\t') for l in (HERE / 'cau_kiem_tra.tsv').read_text('utf-8').splitlines() if l.strip()]
    ty, tt = np.array([r[0] for r in rows]), [r[1] for r in rows]
    seen = {normalize(t) for t in texts}
    same = [t for t in tt if normalize(t) in seen]
    cv = []
    for tr, va in GroupKFold(5).split(texts, y, groups):
        m = Model().fit([texts[i] for i in tr], y[tr])
        cv.append(f1_score(y[va], m.predict([texts[i] for i in va]), average='macro'))
    m = Model().fit(texts, y)
    pred, conf = m.predict(tt), m.proba(tt).max(1)
    n, size = export(m, HERE.parents[1] / 'lib/features/assistant/finai_ai/trong_so.dart')
    labels = m.lr.classes_.tolist(); cm = confusion_matrix(ty, pred, labels=labels)
    lines = ['# Kết quả bộ hiểu ý định', '',
      f'- Câu huấn luyện: {len(texts)}, sinh từ {len(set(groups))} mẫu câu viết tay.',
      f'- Câu kiểm tra viết riêng: {len(tt)}; trùng hoàn toàn với câu huấn luyện: {len(same)}.',
      f'- Kiểm tra chéo 5 phần, tách theo mẫu câu: Macro-F1 {np.mean(cv):.3f} (từng phần: {", ".join(f"{v:.2f}" for v in cv)}).',
      f'- Bộ kiểm tra: đúng {(pred == ty).sum()}/{len(ty)}, Macro-F1 {f1_score(ty, pred, average="macro"):.3f}.',
      f'- Mô hình: {n} đặc trưng, tệp Dart {size // 1024} KB.', '',
      'Câu mẫu và câu kiểm tra do trợ lý AI soạn, chưa phải câu của người dùng thật, và mẫu câu đã được bổ sung sau khi xem lỗi. Vì vậy điểm bộ kiểm tra cao hơn thực tế; điểm kiểm tra chéo sát thực tế hơn. Nhóm cần thay bộ kiểm tra bằng câu tự viết trước khi đưa số vào báo cáo.', '',
      '```', classification_report(ty, pred, zero_division=0), '```', '', 'Ma trận nhầm lẫn (hàng: đúng, cột: đoán):', '',
      '| | ' + ' | '.join(labels) + ' |', '|---' * (len(labels) + 1) + '|']
    lines += [f'| {l} | ' + ' | '.join(map(str, r)) + ' |' for l, r in zip(labels, cm)]
    lines += ['', 'Câu đoán sai:', ''] + [f'- "{t}": đúng {a}, đoán {p} ({c:.0%})' for t, a, p, c in zip(tt, ty, pred, conf) if a != p]
    (HERE / 'ket_qua.md').write_text('\n'.join(lines) + '\n', 'utf-8')
    print('\n'.join(lines))
    probs = m.proba(tt)
    (HERE / 'doi_chieu.json').write_text(json.dumps([{'text': t, 'label': labels[p.argmax()], 'p': round(float(p.max()), 3)} for t, p in zip(tt, probs)], ensure_ascii=False, indent=1), 'utf-8')
    print('đúng:', sorted(np.round(conf[pred == ty], 2))[:12], 'sai:', np.round(conf[pred != ty], 2))
