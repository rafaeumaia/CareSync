"""Regras de Medicamentos compartilhadas entre views (ex.: `today/` e o Início)."""

import datetime

from .models import Medication, MedicationIntake


def doses_for_day(care_recipient, day):
    """Doses de [day] de cada medicamento ativo da pessoa.

    Devolve uma lista, na ordem de cadastro, de dicts com `id`, `name`,
    `dosage`, `frequency` e `doses`; cada dose tem `schedule` (id ou
    `None`), `time`, `intake` (a tomada, ou `None`) e `taken`:
    - uma dose por horário que vale no dia (diários sempre; semanais só no
      dia da semana deles);
    - medicamento sem nenhum horário (ex.: "Quando necessário"): uma dose
      sem horário;
    - tomadas do dia sem horário correspondente (horário removido, ou dose
      sem horário registrada) continuam aparecendo.

    Três consultas: medicamentos, horários (prefetch) e tomadas do dia.
    """
    medications = list(
        Medication.objects.filter(care_recipient=care_recipient, is_active=True)
        .prefetch_related("schedules")
        .order_by("created_at", "id")
    )
    intakes = MedicationIntake.objects.filter(medication__in=medications, date=day).select_related(
        "recorded_by"
    )
    by_dose = {(i.medication_id, i.scheduled_time): i for i in intakes}

    result = []
    for medication in medications:
        doses = []
        schedules = list(medication.schedules.all())
        for schedule in schedules:
            if not schedule.applies_to(day):  # semanal em outro dia
                continue
            intake = by_dose.pop((medication.pk, schedule.time), None)
            doses.append({"schedule": schedule.pk, "time": schedule.time, "intake": intake})
        if not schedules:  # ex.: "Quando necessário" sem horário fixo
            intake = by_dose.pop((medication.pk, None), None)
            doses.append({"schedule": None, "time": None, "intake": intake})
        for (medication_id, time), intake in list(by_dose.items()):
            if medication_id == medication.pk:
                doses.append({"schedule": intake.schedule_id, "time": time, "intake": intake})
                del by_dose[(medication_id, time)]
        # Sem horário primeiro; depois por horário.
        doses.sort(key=lambda d: (d["time"] is not None, d["time"] or datetime.time.min))
        for dose in doses:
            dose["taken"] = dose["intake"] is not None
        result.append(
            {
                "id": medication.pk,
                "name": medication.name,
                "dosage": medication.dosage,
                "frequency": medication.frequency,
                "doses": doses,
            }
        )
    return result
