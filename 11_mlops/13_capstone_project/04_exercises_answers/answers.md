# Ответы к упражнениям по архиву

## 1. Самотест

Из корня репозитория выполните на этапе проверки

```bash
python3 11_mlops/13_capstone_project/02_examples/personal_vault_app.py --self-test
```

Из десяти записей одна относится к посторонним запросам. В реестр
попадают девять. Для вопроса о налоге ожидаем категорию gov и источник
gov_001. Вопрос о пицце должен дать отказ без источников. Самотест
проверяет блокировку учебной инъекции и CSV в памяти.

## 2. Экспорт в новый каталог

```bash
folder=$(mktemp -d) || exit 1
python3 11_mlops/13_capstone_project/02_examples/personal_vault_app.py \
  --query "Когда будет готов загранпаспорт по расписке из МФЦ?" \
  --export-csv "$folder/docs.csv"
head -c 3 "$folder/docs.csv" | od -An -tx1
head -n 3 "$folder/docs.csv"
```

Ищите gov_002 среди источников. Режим extractive обозначает цитату.
Байты ef bb bf перед первой строкой указывают на UTF-8 BOM.
