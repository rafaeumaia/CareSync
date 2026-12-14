import datetime
import hashlib
import uuid
from decimal import Decimal

import pytest
from django.urls import reverse

from apps.appointments.models import Appointment
from apps.care.tests.conftest import make_user
from apps.health.models import HealthIndicator
from apps.medications.models import MedicationIntake
from apps.medications.tests.conftest import make_medication
from apps.nutrition.models import FoodRecord, HydrationRecord
from apps.nutrition.tests.conftest import at, local, make_plan
from apps.reports.models import Report

from .conftest import pdf_pages, pdf_text

pytestmark = pytest.mark.django_db

# 01/12/2026 15h em São Paulo.
NOW = "2026-12-01T18:00:00"
NOVEMBER = {"from": "2026-11-01", "to": "2026-11-30"}


def list_url(recipient):
    return reverse("report-list", args=[recipient.pk])


def detail_url(recipient, report_id):
    return reverse("report-detail", args=[recipient.pk, report_id])


def download_url(recipient, report_id):
    return reverse("report-download", args=[recipient.pk, report_id])


def generate(client, recipient, payload=None, now=NOW):
    with at(now):
        return client.post(list_url(recipient), payload or NOVEMBER, format="json")


def download(client, recipient, report_id):
    response = client.get(download_url(recipient, report_id))
    return response, b"".join(response.streaming_content) if response.status_code == 200 else b""


def text_of(client, recipient, payload=None, now=NOW):
    report = generate(client, recipient, payload, now).json()
    return pdf_text(download(client, recipient, report["id"])[1])


# Dados ------------------------------------------------------------------------------


def appointment(recipient, day, time="10:00", **fields):
    return Appointment.objects.create(
        care_recipient=recipient,
        date=day,
        time=datetime.time.fromisoformat(time) if time else None,
        **fields,
    )


def take(medication, day, time):
    return MedicationIntake.objects.create(
        medication=medication,
        schedule=medication.schedules.filter(time=time).first() if time else None,
        date=day,
        scheduled_time=datetime.time.fromisoformat(time) if time else None,
        taken_at=local(day, int(time[:2]) if time else 9, 5),
    )


def measure(recipient, kind, when, **values):
    if kind == "pressure":
        values.setdefault("systolic", Decimal("126"))
        values.setdefault("diastolic", Decimal("80"))
    else:
        values.setdefault("value", Decimal("109"))
    return HealthIndicator.objects.create(
        care_recipient=recipient, type=kind, measured_at=when, **values
    )


def drink(recipient, amount, when):
    return HydrationRecord.objects.create(
        care_recipient=recipient, amount_ml=amount, recorded_at=when
    )


@pytest.fixture
def novembro(maria):
    """Registros da Maria dentro e fora de novembro/2026."""
    appointment(maria, "2026-11-10", "15:30", doctor="Dr. Carlos Silva", specialty="Cardiologia")
    appointment(maria, "2026-11-20", None, doctor="Dra. Ana Lima", status="cancelada")
    appointment(maria, "2026-12-05", doctor="Dr. Dezembro")
    appointment(maria, "2026-10-31", doctor="Dr. Outubro")

    losartana = make_medication(maria, "Losartana", times=("08:00", "20:00"), frequency="2x_dia")
    take(losartana, "2026-11-15", "08:00")
    take(losartana, "2026-10-31", "20:00")  # fora
    make_medication(maria, "Alendronato", frequency="semanalmente", times=((1, "07:00"),))

    measure(maria, "pressure", local("2026-11-12", 8, 30), systolic=Decimal("131"))
    measure(maria, "temperature", local("2026-11-13", 14), value=Decimal("36.70"))
    measure(maria, "weight", local("2026-10-15"), value=Decimal("70"))  # fora

    item = make_plan(maria, "Almoço", "almoco", "12:00", 0)
    FoodRecord.objects.create(
        care_recipient=maria,
        meal_plan_item=item,
        date="2026-11-14",
        name="Almoço",
        meal_type="almoco",
        time=datetime.time(12),
    )
    FoodRecord.objects.create(care_recipient=maria, date="2026-11-14", name="Sopa da noite")

    drink(maria, 500, local("2026-11-14", 8))
    drink(maria, 700, local("2026-11-14", 15))
    drink(maria, 300, local("2026-11-15", 10))
    return maria


# Modelo e histórico -------------------------------------------------------------------


def test_01_02_03_04_gerar_cria_registro(client_member, member, maria):
    response = generate(client_member, maria)

    assert response.status_code == 201
    body = response.json()
    report = Report.objects.get(pk=body["id"])
    assert report.care_recipient == maria
    assert report.generated_by == member
    assert (report.period_start, report.period_end) == (
        datetime.date(2026, 11, 1),
        datetime.date(2026, 11, 30),
    )
    assert report.sections == [
        "indicadores",
        "consultas",
        "medicamentos",
        "alimentacao",
        "hidratacao",
    ]
    assert body["period_start"] == "2026-11-01"
    assert body["period_end"] == "2026-11-30"
    assert body["generated_by"] == {"id": str(member.pk), "full_name": member.full_name}
    assert body["generated_at"] == "2026-12-01T15:00:00-03:00"
    assert body["file_size"] == report.file_size > 0
    assert body["download_url"].endswith(download_url(maria, report.pk))
    assert "file" not in body


def test_campos_do_cliente_ignorados(client_a, user_a, maria, jose):
    other = make_user("eva@example.com")
    response = generate(
        client_a,
        maria,
        {
            **NOVEMBER,
            "care_recipient": str(jose.pk),
            "generated_by": str(other.pk),
            "generated_at": "2000-01-01T00:00:00Z",
            "file": "/etc/passwd",
        },
    )
    report = Report.objects.get(pk=response.json()["id"])
    assert report.care_recipient == maria
    assert report.generated_by == user_a
    assert report.generated_at.year == 2026
    assert report.file.name.startswith(f"reports/{maria.pk}/")


def test_05_historico_mais_recente_primeiro(client_a, maria):
    first = generate(client_a, maria, now="2026-12-01T10:00:00").json()
    second = generate(client_a, maria, {"from": "2026-10-01", "to": "2026-10-31"}).json()
    listing = client_a.get(list_url(maria)).json()
    assert [r["id"] for r in listing] == [second["id"], first["id"]]
    assert client_a.get(detail_url(maria, first["id"])).json()["period_end"] == "2026-11-30"


def test_secoes_escolhidas(client_a, novembro):
    response = generate(client_a, novembro, {**NOVEMBER, "sections": ["hidratacao", "consultas"]})
    assert response.json()["sections"] == ["consultas", "hidratacao"]
    text = pdf_text(download(client_a, novembro, response.json()["id"])[1])
    assert "Consultas" in text
    assert "Hidratação" in text
    assert "Indicadores de saúde" not in text
    assert "Losartana" not in text


def test_sem_edicao(client_a, maria):
    # A exclusão existe (ver `test_report_delete.py`); a edição, não.
    report_id = generate(client_a, maria).json()["id"]
    assert client_a.patch(detail_url(maria, report_id), {}).status_code == 405
    assert client_a.put(detail_url(maria, report_id), {}).status_code == 405


# Período --------------------------------------------------------------------------------


def test_06_periodo_de_um_dia(client_a, maria):
    response = generate(client_a, maria, {"from": "2026-11-15", "to": "2026-11-15"})
    assert response.status_code == 201


@pytest.mark.parametrize(
    ("payload", "field"),
    [
        ({"from": "2026-11-30", "to": "2026-11-01"}, "from"),
        ({"from": "01/11/2026", "to": "2026-11-30"}, "from"),
        ({"from": "2026-11-01", "to": "2026-02-30"}, "to"),
        ({"to": "2026-11-30"}, "from"),
        ({"from": "2026-11-01"}, "to"),
        ({**NOVEMBER, "sections": []}, "sections"),
        ({**NOVEMBER, "sections": ["laboratorio"]}, "sections"),
        ({"from": "2025-01-01", "to": "2026-01-02"}, "to"),  # 367 dias
    ],
    ids=[
        "from>to",
        "from-invalido",
        "to-invalido",
        "sem-from",
        "sem-to",
        "secoes-vazias",
        "secao-invalida",
        "periodo-longo",
    ],
)
def test_07_08_periodo_invalido(client_a, maria, payload, field):
    response = generate(client_a, maria, payload)
    assert response.status_code == 400
    assert field in response.json()
    assert not Report.objects.exists()


def test_periodo_de_um_ano_e_aceito(client_a, maria):
    assert generate(client_a, maria, {"from": "2025-12-01", "to": "2026-11-30"}).status_code == 201


def test_09_periodo_sem_dados_gera_pdf_valido(client_a, maria):
    response = generate(client_a, maria)
    content = download(client_a, maria, response.json()["id"])[1]
    assert content.startswith(b"%PDF-")
    text = pdf_text(content)
    assert "Nenhum registro no período selecionado." in text
    assert text.count("Nenhum registro no período.") == 5  # uma por seção


# Dados -----------------------------------------------------------------------------------


def test_10_11_consultas_do_periodo(client_a, novembro):
    text = text_of(client_a, novembro)
    assert "Dr. Carlos Silva" in text
    assert "Cardiologia" in text
    assert "10/11/2026" in text
    assert "15:30" in text
    assert "Dra. Ana Lima" in text
    assert "Cancelada" in text
    assert "Agendada" in text
    assert "Dr. Dezembro" not in text
    assert "Dr. Outubro" not in text


def test_12_13_medicamentos_e_tomadas(client_a, novembro):
    text = text_of(client_a, novembro)
    assert "Losartana" in text
    assert "2x ao dia" in text
    assert "08:00, 20:00" in text
    assert "Seg 07:00" in text  # semanal com o dia da semana
    assert "Tomadas registradas no período" in text
    assert "15/11/2026" in text
    assert "31/10/2026" not in text  # tomada de outubro fica de fora


def test_medicamento_desativado_com_tomada_no_periodo(client_a, maria):
    antigo = make_medication(maria, "Antigo", times=("09:00",))
    take(antigo, "2026-11-03", "09:00")
    antigo.is_active = False
    antigo.save()
    make_medication(maria, "Inativo sem tomadas", times=("10:00",), is_active=False)
    text = text_of(client_a, maria)
    assert "Antigo" in text
    assert "Desativado" in text
    assert "Inativo sem tomadas" not in text


def test_14_indicadores(client_a, novembro):
    text = text_of(client_a, novembro)
    assert "131/80 mmHg" in text
    assert "12/11/2026 08:30" in text
    assert "36.7 °C" in text
    assert "70 kg" not in text  # outubro


def test_15_alimentacao(client_a, novembro):
    text = text_of(client_a, novembro)
    assert "Almoço" in text
    assert "Sopa da noite" in text
    assert "14/11/2026" in text


def test_16_hidratacao_por_dia(client_a, novembro):
    text = text_of(client_a, novembro)
    assert "1200 ml" in text  # 14/11: 500 + 700
    assert "300 ml" in text  # 15/11
    assert "Meta diária atual: 2000 ml" in text


def test_17_dados_de_outra_pessoa_nao_entram(client_a, novembro, jose):
    appointment(jose, "2026-11-10", doctor="Médico do José")
    make_medication(jose, "Remédio do José", times=("08:00",))
    measure(jose, "glucose", local("2026-11-10"), value=Decimal("222"))
    FoodRecord.objects.create(care_recipient=jose, date="2026-11-10", name="Refeição do José")
    drink(jose, 999, local("2026-11-10"))
    text = text_of(client_a, novembro)
    for leaked in ("José", "Médico do José", "Remédio do José", "222", "Refeição do José", "999"):
        assert leaked not in text


# PDF ------------------------------------------------------------------------------------


def test_18_19_20_arquivo_pdf_valido(client_a, novembro, settings):
    report = Report.objects.get(pk=generate(client_a, novembro).json()["id"])
    content = report.file.read()
    assert content.startswith(b"%PDF-")
    assert content.rstrip().endswith(b"%%EOF")
    assert len(content) == report.file_size > 1000
    assert hashlib.sha256(content).hexdigest() == report.sha256
    assert pdf_pages(content) >= 1
    # Guardado no storage configurado (nos testes, uma pasta temporária).
    assert report.file.path.startswith(str(settings.MEDIA_ROOT))


def test_21_22_23_identificacao(client_a, user_a, novembro):
    text = text_of(client_a, novembro)
    assert "CareSync" in text
    assert "Relatório de cuidados" in text
    assert "Maria Silva" in text
    assert "01/11/2026 a 30/11/2026" in text
    assert "01/12/2026 às 15:00" in text  # geração, no fuso da pessoa
    assert user_a.full_name in text
    assert "Página 1 de" in text


def test_24_secao_sem_dados(client_a, maria):
    appointment(maria, "2026-11-10", doctor="Dr. Único")
    text = text_of(client_a, maria)
    assert "Dr. Único" in text
    assert "Nenhum registro no período selecionado." not in text
    assert text.count("Nenhum registro no período.") == 4  # as outras 4 seções


def test_texto_digitado_e_escapado(client_a, maria):
    appointment(maria, "2026-11-10", doctor="<b>Dr. & Cia</b>")
    text = text_of(client_a, maria)
    assert "<b>Dr. & Cia</b>" in text


def test_muitos_registros_quebram_pagina(client_a, maria):
    for day in range(1, 31):
        for hour in (6, 9, 12, 15, 18, 21):
            measure(maria, "glucose", local(f"2026-11-{day:02d}", hour), value=Decimal("100"))
    report = generate(client_a, maria).json()
    content = download(client_a, maria, report["id"])[1]
    pages = pdf_pages(content)
    assert pages > 3
    assert f"Página {pages} de {pages}" in pdf_text(content)


def test_gera_pdf_real_para_inspecao(client_a, novembro, tmp_path):
    """Gera um PDF completo e o grava em disco, para conferir que abre."""
    content = download(client_a, novembro, generate(client_a, novembro).json()["id"])[1]
    path = tmp_path / "relatorio-maria-novembro.pdf"
    path.write_bytes(content)
    assert pdf_pages(path.read_bytes()) >= 1


# Imutabilidade ----------------------------------------------------------------------------


def test_25_a_29_pdf_antigo_nao_muda(client_a, maria):
    consulta = appointment(maria, "2026-11-10", doctor="Dr. Original")
    indicador = measure(maria, "glucose", local("2026-11-10"), value=Decimal("109"))
    remedio = make_medication(maria, "Remédio Antigo", times=("08:00",))
    old = generate(client_a, maria).json()
    old_bytes = download(client_a, maria, old["id"])[1]

    consulta.doctor = "Dr. Corrigido"
    consulta.save()
    indicador.value = Decimal("118")
    indicador.save()
    remedio.is_active = False
    remedio.save()

    again = download(client_a, maria, old["id"])[1]
    assert again == old_bytes
    old_text = pdf_text(again)
    assert "Dr. Original" in old_text
    assert "109 mg/dL" in old_text
    assert "Remédio Antigo" in old_text

    new_text = text_of(client_a, maria)
    assert "Dr. Corrigido" in new_text
    assert "118 mg/dL" in new_text
    assert "Remédio Antigo" not in new_text
    assert Report.objects.count() == 2


# Download e permissões ---------------------------------------------------------------------


def test_30_33_34_membro_baixa(client_a, client_member, maria):
    report_id = generate(client_a, maria).json()["id"]
    response, content = download(client_member, maria, report_id)
    assert response.status_code == 200
    assert response["Content-Type"] == "application/pdf"
    assert response["Content-Disposition"] == (
        'attachment; filename="caresync-relatorio-2026-11-01-a-2026-11-30.pdf"'
    )
    assert response["Cache-Control"] == "private, no-store"
    assert content.startswith(b"%PDF-")


def test_download_com_accept_pdf(client_a, maria):
    report_id = generate(client_a, maria).json()["id"]
    response = client_a.get(download_url(maria, report_id), HTTP_ACCEPT="application/pdf")
    assert response.status_code == 200


def test_31_sem_vinculo_404(client_a, client_b, maria):
    report_id = generate(client_a, maria).json()["id"]
    assert client_b.get(list_url(maria)).status_code == 404
    assert client_b.get(detail_url(maria, report_id)).status_code == 404
    assert download(client_b, maria, report_id)[0].status_code == 404
    assert generate(client_b, maria).status_code == 404


def test_32_relatorio_de_outra_pessoa_pela_url(client_a, client_b, maria, jose):
    report_id = generate(client_a, maria).json()["id"]
    # B tem vínculo com José, mas o relatório é da Maria.
    assert client_b.get(detail_url(jose, report_id)).status_code == 404
    assert download(client_b, jose, report_id)[0].status_code == 404
    assert client_b.get(list_url(jose)).json() == []


def test_404_igual_para_inexistente_e_alheio(client_a, client_b, maria, jose):
    report_id = generate(client_a, maria).json()["id"]
    alheio = client_b.get(download_url(jose, report_id), HTTP_ACCEPT="application/json")
    inexistente = client_b.get(download_url(jose, 999_999), HTTP_ACCEPT="application/json")
    assert alheio.status_code == inexistente.status_code == 404
    assert alheio.content == inexistente.content


def test_exige_autenticacao(api_client, client_a, maria):
    report_id = generate(client_a, maria).json()["id"]
    assert api_client.get(list_url(maria)).status_code == 401
    assert api_client.get(download_url(maria, report_id)).status_code == 401
    assert api_client.post(list_url(maria), NOVEMBER).status_code == 401


def test_pessoa_inexistente(client_a):
    assert client_a.get(list_url(type("X", (), {"pk": uuid.uuid4()}))).status_code == 404


# Pessoa arquivada -------------------------------------------------------------------------------


def test_35_36_37_arquivada(client_a, maria):
    old_id = generate(client_a, maria).json()["id"]
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))

    assert [r["id"] for r in client_a.get(list_url(maria)).json()] == [old_id]
    assert download(client_a, maria, old_id)[0].status_code == 200
    new = generate(client_a, maria)
    assert new.status_code == 201
    assert download(client_a, maria, new.json()["id"])[1].startswith(b"%PDF-")


# Fuso horário -----------------------------------------------------------------------------------


def test_38_39_sao_paulo_perto_da_virada_utc(client_a, maria):
    # 23:30 do dia 30/11 em São Paulo = 02:30 UTC de 01/12: entra em novembro.
    measure(maria, "glucose", local("2026-11-30", 23, 30), value=Decimal("141"))
    drink(maria, 450, local("2026-11-30", 23, 40))
    # 00:30 do dia 01/11 em São Paulo = 03:30 UTC: entra; 23:59 de 31/10 não.
    measure(maria, "glucose", local("2026-11-01", 0, 30), value=Decimal("142"))
    measure(maria, "glucose", local("2026-10-31", 23, 59), value=Decimal("143"))

    text = text_of(client_a, maria)
    assert "30/11/2026 23:30" in text
    assert "141 mg/dL" in text
    assert "450 ml" in text
    assert "142 mg/dL" in text
    assert "143 mg/dL" not in text


def test_40_lisboa(client_a, maria):
    maria.timezone = "Europe/Lisbon"
    maria.save()
    # 02:30 UTC de 01/12 é 01/12 em Lisboa: fica fora de novembro.
    measure(
        maria,
        "glucose",
        datetime.datetime(2026, 12, 1, 2, 30, tzinfo=datetime.UTC),
        value=Decimal("141"),
    )
    measure(
        maria,
        "glucose",
        datetime.datetime(2026, 11, 30, 23, 30, tzinfo=datetime.UTC),
        value=Decimal("150"),
    )
    text = text_of(client_a, maria)
    assert "141 mg/dL" not in text
    assert "150 mg/dL" in text
    assert "30/11/2026 23:30" in text  # horário local de Lisboa
    assert "01/12/2026 às 18:00" in text  # geração em Lisboa (18:00 UTC)
