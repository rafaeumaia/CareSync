import datetime

from drf_spectacular.utils import OpenApiExample, OpenApiResponse, extend_schema
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.appointments.services import next_and_today
from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin
from apps.health.services import latest_by_type
from apps.medications.services import doses_for_day
from apps.nutrition.services import hydration_for_day, meals_for_day

from .serializers import DashboardTodaySerializer

EXAMPLE = {
    "date": "2026-12-01",
    "care_recipient": {
        "id": "3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23",
        "full_name": "Maria Silva",
        "timezone": "America/Sao_Paulo",
        "is_archived": False,
    },
    "appointments": {
        "next": {
            "id": 7,
            "date": "2026-12-03",
            "time": "15:30",
            "doctor": "Dr. Carlos Silva",
            "specialty": "Cardiologia",
            "location": "Clínica Saúde Total",
            "status": "agendada",
            "days_until": 2,
        },
        "today": [],
    },
    "medications": {
        "count": 1,
        "doses_total": 2,
        "doses_taken": 1,
        "doses": [
            {
                "medication_id": 4,
                "name": "Losartana",
                "dosage": "50mg",
                "frequency": "2x_dia",
                "schedule": 10,
                "time": "08:00",
                "taken": True,
                "intake": {"id": 31, "taken_at": "2026-12-01T08:05:00-03:00"},
            },
            {
                "medication_id": 4,
                "name": "Losartana",
                "dosage": "50mg",
                "frequency": "2x_dia",
                "schedule": 11,
                "time": "20:00",
                "taken": False,
                "intake": None,
            },
        ],
    },
    "nutrition": {
        "meals_total": 1,
        "meals_completed": 1,
        "meals": [
            {
                "plan_item_id": 2,
                "name": "Almoço",
                "meal_type": "almoco",
                "time": "12:00",
                "completed": True,
                "food_record_id": 15,
            }
        ],
        "other_food_records": [],
    },
    "hydration": {
        "goal_ml": 2000,
        "consumed_ml": 1250,
        "remaining_ml": 750,
        "progress_percent": 63,
    },
    "indicators": {
        "pressure": {
            "id": 9,
            "measured_at": "2026-12-01T08:30:00-03:00",
            "value": None,
            "systolic": 126,
            "diastolic": 80,
            "unit": "mmHg",
        },
        "glucose": None,
        "temperature": None,
        "weight": None,
    },
}


class DashboardTodayView(CareRecipientScopedMixin, APIView):
    """Início da pessoa cuidada: um resumo de hoje de todas as áreas, numa
    chamada. Só agrega dados existentes (nada é guardado) e reutiliza as
    regras de cada área."""

    permission_classes = [IsAuthenticated, IsCareRecipientMember]
    http_method_names = ["get", "head", "options"]

    @extend_schema(
        summary="Resumo de hoje (Início)",
        description=(
            '"Hoje" é o dia no fuso horário da pessoa cuidada (`date` na resposta), nunca o '
            "do servidor. Qualquer conta com vínculo; somente leitura; pessoa arquivada "
            "continua acessível.\n\n"
            "- `appointments.next`: próxima consulta agendada de hoje em diante, com "
            "`days_until`; `appointments.today`: as de hoje.\n"
            "- `medications`: doses de hoje (mesma regra de `medications/today/`), com "
            "contadores.\n"
            "- `nutrition`: refeições planejadas de hoje com `completed`, e as fora do plano.\n"
            "- `hydration`: meta, total real, restante (nunca negativo) e percentual (até 100), "
            "com a mesma regra de `nutrition/today/`.\n"
            "- `indicators`: só a última medição de cada tipo."
        ),
        responses={
            200: DashboardTodaySerializer,
            401: OpenApiResponse(description="Sem autenticação."),
            404: OpenApiResponse(description="Pessoa cuidada sem vínculo com a conta."),
        },
        examples=[OpenApiExample("Maria hoje", value=EXAMPLE, response_only=True)],
    )
    def get(self, request, *args, **kwargs):
        recipient = self.care_recipient
        today = recipient.today()

        upcoming, appointments_today = next_and_today(recipient, today)
        next_appointment = None
        if upcoming is not None:
            next_appointment = {
                **_appointment(upcoming),
                "days_until": (upcoming.date - today).days,
            }

        medications = doses_for_day(recipient, today)
        doses = [
            {
                "medication_id": medication["id"],
                "name": medication["name"],
                "dosage": medication["dosage"],
                "frequency": medication["frequency"],
                **dose,
            }
            for medication in medications
            for dose in medication["doses"]
        ]
        # Todas as doses do dia por horário (sem horário primeiro).
        doses.sort(
            key=lambda d: (
                d["time"] is not None,
                d["time"] or datetime.time.min,
                d["medication_id"],
            )
        )

        meals, others = meals_for_day(recipient, today)
        hydration = hydration_for_day(recipient, today)

        data = {
            "date": today,
            "care_recipient": recipient,
            "appointments": {
                "next": next_appointment,
                "today": [_appointment(a) for a in appointments_today],
            },
            "medications": {
                "count": sum(1 for m in medications if m["doses"]),
                "doses_total": len(doses),
                "doses_taken": sum(1 for d in doses if d["taken"]),
                "doses": doses,
            },
            "nutrition": {
                "meals_total": len(meals),
                "meals_completed": sum(1 for m in meals if m["completed"]),
                "meals": [
                    {
                        "plan_item_id": m["plan_item"].pk,
                        "name": m["plan_item"].name,
                        "meal_type": m["plan_item"].meal_type,
                        "time": m["plan_item"].time,
                        "completed": m["completed"],
                        "food_record_id": m["food_record"].pk if m["food_record"] else None,
                    }
                    for m in meals
                ],
                "other_food_records": others,
            },
            "hydration": hydration,
            "indicators": latest_by_type(recipient),
        }
        return Response(DashboardTodaySerializer(data).data)


def _appointment(appointment):
    return {
        "id": appointment.pk,
        "date": appointment.date,
        "time": appointment.time,
        "doctor": appointment.doctor,
        "specialty": appointment.specialty,
        "location": appointment.location,
        "status": appointment.status,
    }
