# Сертификации DevOps / SRE / Cloud

## Обзор сертификаций по уровням

### Kubernetes

**CKA (Certified Kubernetes Administrator)** — самая ценная k8s сертификация.
- Формат: практический экзамен в терминале (2 часа), задачи в реальном кластере
- Темы: cluster setup, workloads, services, networking, storage, security, troubleshooting
- Стоимость: $395 (включает одну повторную попытку)
- Подготовка: [Killer.sh simulator](https://killer.sh) + Killercoda CKA scenarios
- Курс с лабами: [KodeKloud CKA](https://kodekloud.com/learning-path/cka/)

**[CKAD](https://training.linuxfoundation.org/certification/certified-kubernetes-application-developer-ckad/)
(Certified Kubernetes Application Developer)**
- Для разработчиков, не администраторов
- Темы: Pod design, configuration, multi-container, observability, services, state
- Стоимость: $395

**[CKS](https://training.linuxfoundation.org/certification/certified-kubernetes-security-specialist/)
(Certified Kubernetes Security Specialist)**
- Требует действующий CKA
- Темы: cluster hardening, system hardening, supply chain security, monitoring, runtime security
- Стоимость: $395
- Подготовка: [Killercoda CKS](https://killercoda.com/killer-shell-cks)
  (бесплатные лабы) и
  [KodeKloud CKS](https://learn.kodekloud.com/user/courses/certified-kubernetes-security-specialist-cks)

### AWS

**AWS Cloud Practitioner**
- Начальный уровень: хороший старт знакомства с AWS
- Стоимость: $100

**AWS Solutions Architect Associate (SAA-C03)**
- Самая популярная AWS сертификация
- Формат: 65 вопросов с множественным выбором, 130 минут
- Темы: compute, storage, database, networking, security, cost optimization
- Стоимость: $300
- Лучший курс: [Adrian Cantrill](https://learn.cantrill.io/) или Stephane Maarek (Udemy)

**AWS DevOps Engineer Professional (DOP-C02)**
- Формальных пререквизитов нет (AWS отменила обязательную Associate-
  сертификацию); рекомендуется ~2 года опыта работы с AWS. На практике
  удобно идти после SAA или CloudOps Engineer – Associate
- Темы: CI/CD pipelines, IaC (CloudFormation), monitoring, incident management
- Стоимость: $300

**AWS Certified CloudOps Engineer – Associate (SOA-C03)**
- Преемник AWS SysOps Administrator Associate (SOA-C02) — экзамен
  переименован и обновлён
- Операционная работа: мониторинг, автоматизация, Storage, HA

### HashiCorp / Terraform

**Terraform Associate (004)**
- Базовое понимание Terraform; версия 004 пришла на смену 003
- Формат: онлайн, вопросы с выбором ответа; точное число вопросов,
  длительность и цену уточняйте на официальной странице
- Подготовка: [официальная страница сертификации](https://developer.hashicorp.com/certifications/infrastructure-automation)

### Linux

**LFCS (Linux Foundation Certified System Administrator)**
- Практический экзамен на работающей системе
- Темы: essential commands, файловая система, пользователи, сервисы, сеть
- Стоимость: $395
- Курс с лабами:
  [KodeKloud LFCS](https://learn.kodekloud.com/user/courses/linux-foundation-certified-system-administrator-lfcs)

**RHCSA (Red Hat Certified System Administrator)**
- Для RHEL/Fedora администраторов
- Практический экзамен
- Стоимость: $400

**[LPIC-1](https://www.lpi.org/our-certifications/lpic-1-overview/)**
- Вендор-нейтральная сертификация из двух экзаменов (101 и 102)
- Бесплатные учебники LPI:
  [101](https://learning.lpi.org/pdfstore/LPI-Learning-Material-101-500-en.pdf),
  [102](https://learning.lpi.org/pdfstore/LPI-Learning-Material-102-500-en.pdf)
  (PDF)

### Сети

**[CCNA](https://www.cisco.com/site/us/en/learn/training-certifications/certifications/enterprise/ccna/index.html)
(Cisco Certified Network Associate)**
- Сетевой фундамент: маршрутизация, коммутация, IP-адресация
- Курсы: [Jeremy's IT Lab](https://courses.jeremysitlab.com/courses/)
  (бесплатно, очень подробно; есть
  [плейлист на YouTube](https://www.youtube.com/playlist?list=PLxbwE86jKRgMpuZuLBivzlM8s2Dk5lXBQ)),
  [CBT Nuggets](https://www.cbtnuggets.com/it-training/cisco/ccna) (платно)

### Базы данных

**[EDB PostgreSQL Associate](https://www.enterprisedb.com/course/postgresql-13-associate-certification)**
- Базовое администрирование PostgreSQL

## Стратегия подготовки

### CKA (пример)

```
Неделя 1-2: Теория
  - Kubernetes docs: Concepts раздел
  - Kubernetes in Action (книга)
  
Неделя 3-4: Практика
  - Killercoda CKA scenarios: https://killercoda.com/killer-shell-cka
  - Поднять кластер kubeadm локально (KVM или k8s-the-hard-way)

Неделя 5-6: Mock exams
  - Killer.sh simulator (2 сессии включены в экзамен)
  - https://www.udemy.com/course/certified-kubernetes-administrator/

За день до экзамена:
  - Прочитать kubernetes.io/docs shorturl list
  - Убедиться что знаешь alias k=kubectl и экспортировать его первым делом
```

### Полезные alias на экзамене CKA

```bash
# первые команды на экзамене CKA
alias k=kubectl
export do="--dry-run=client -o yaml"
export now="--force --grace-period 0"

# быстрое создание ресурсов
k run nginx --image=nginx $do > pod.yaml
k create deployment nginx --image=nginx --replicas=3 $do > deploy.yaml
k create service clusterip nginx --tcp=80:80 $do > svc.yaml

# autocomplete (важно!)
source <(kubectl completion bash)
complete -F __start_kubectl k
```

## ROI — что реально даёт

| Сертификат | Рост зарплаты | Ценность для работодателя |
|-----------|---------------|--------------------------|
| CKA | +10-20% | Высокая (практический экзамен = реальные навыки) |
| AWS SAA | +5-15% | Средняя (много "бумажных" кандидатов) |
| Terraform Associate | +5% | Низкая (слишком лёгкий) |
| CKAD | +5-10% | Средняя |
| CKS | +15-25% | Высокая (редкая, требует CKA) |

**Важнее сертификации:** реальные проекты в GitHub, contribution в open-source, написанные посты/статьи.

## Платформы для практики

- [Killercoda](https://killercoda.com/) — бесплатные k8s labs в браузере
- [Killer.sh](https://killer.sh/) — simulator экзамена CKA/CKAD/CKS (платный, ~$30)
- [KodeKloud](https://kodekloud.com/) — практические курсы с labs
- [Play with Kubernetes](https://labs.play-with-k8s.com/) — бесплатный playground
- [AWS Skill Builder](https://skillbuilder.aws/) — бесплатные AWS labs
