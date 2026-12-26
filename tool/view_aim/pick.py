# 쓸 사진 고르기 → list.json [[주소, 갈래], …]
# 위키미디어 공용에서 온 CC0 사진만. 그림·전시품·기계처럼 '구도를 잡고 찍은 일상 사진'이 아닌 것은 설명 글로 거른다.
import collections
import glob
import json
import random
import re

import pyarrow.parquet as pq

DROP = re.compile(r'painting|drawing|black and white|illustrat|\bmap\b|engrav|sketch|document|poster|sculpt|statue|logo|diagram|vintage|old photo|sepia|book|text |stamp|coin|screenshot|collage|aerial view of the earth|x-ray|microscop|frame|print of|white background|black background|graffiti|mural|sign ',re.I)
DROP_TOO = re.compile(r'museum|artifact|artefact|pottery|ceramic|figurine|carv|relief|archaeolog|medal|ancient|display case|glass case|exhibit|ornament|inscription|tapestry|embroider|costume|manuscript|calligraph|jar\b|vessel|weapon|sword|helmet|coat of arms|flag of|altar|icon of|grey background|gray background|plain|x-ray|insect|beetle|fungus|mushroom|scientific|specimen|machine|engine|aircraft|locomotive|train\b|tractor|military|soldier|uniform',re.I)
# 사람이 주인공인 사진 (셀카가 많은 앱이라 따로 많이 모은다)
WHO = re.compile(r"^(?:the image (?:shows|features|depicts|captures) |this is |in this image|an? )?(?:a |an |the )?(?:close-?up |portrait |photo(?:graph)? |image )?(?:of )?(?:a |an |the )?(?:smiling |young |beautiful |old(?:er)? |elderly |little |asian |african |korean |japanese )*(?:woman|girl|man|boy|child|person|lady|baby|couple|portrait)\b",re.I)
WHO_DROP = re.compile(r'painting|drawing|black and white|black-and-white|illustrat|\bmap\b|engrav|sketch|document|poster|sculpt|statue|logo|diagram|vintage|old photo|sepia|book|stamp|coin|screenshot|collage|print of|graffiti|mural|cartoon|mannequin|crowd|group of (?:people|men|women)',re.I)
TOPICS = {'food':r'food|plate|bowl|dish|cake|bread|fruit|salad|breakfast|dessert|meal|pizza|vegetable','cafe':r'coffee|cup|mug|\btea\b|table with|café|cafe|glass of|laptop on','people':r'woman|girl|\bman\b|person|people|couple|child|portrait','street':r'street|building|city|bridge|tower|architecture|alley|house','nature':r'mountain|lake|beach|ocean|forest|sunset|river|field|waterfall|snow','animal':r'\bdog\b|\bcat\b|bird|horse|deer|fox|squirrel','flower':r'flower|rose|tulip|petal|bouquet','inside':r'room|interior|window|chair|sofa|bed |desk|shelf|vase|candle'}
WANT = {'food':1100,'cafe':700,'people':1700,'street':1000,'nature':1100,'animal':500,'flower':500,'inside':900}
PEOPLE = 6500

random.seed(1)
topics = collections.defaultdict(list)
people = []
for name in sorted(glob.glob('m*.parquet')):
    t = pq.read_table(name, columns=['url', 'caption', 'width', 'height', 'license', 'source']).to_pydict()
    for url, text, w, h, terms, source in zip(*[t[k] for k in ('url', 'caption', 'width', 'height', 'license', 'source')]):
        if source != 'Wikimedia Commons' or not terms or 'zero' not in terms or not text:
            continue
        if min(w, h) < 500 or max(w, h) / min(w, h) > 1.9:
            continue
        if WHO.search(text) and not WHO_DROP.search(text):
            people.append(url)
        elif not DROP.search(text) and not DROP_TOO.search(text):
            for kind, words in TOPICS.items():
                if re.search(words, text[:220], re.I):
                    topics[kind].append(url)
                    break
out = [[u, 'person'] for u in random.sample(people, min(PEOPLE, len(people)))]
for kind, urls in topics.items():
    out += [[u, kind] for u in random.sample(urls, min(WANT[kind], len(urls)))]
random.shuffle(out)
json.dump(out, open('list.json', 'w'))
print(collections.Counter(k for _, k in out))
