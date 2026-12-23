#!/usr/bin/env python3
"""Termina as máquinas de rollback antigas que um deploy deixou para trás (#4064).

Quando o "Desligar a blue" de um deploy é cancelado, a máquina mais antiga que ele ia terminar fica parada para sempre,
pagando disco. Aqui só sai máquina do stack, parada há mais de N horas, que não é a atual nem a de rollback. Na dúvida
(parâmetro vazio, congelamento, erro de leitura, data ilegível), nada é terminado. O disco sai junto com a máquina
(DeleteOnTermination do deploy).

O log do repositório é público (#2032): nunca sai ID, ARN nem o texto cru de um erro da AWS.
"""
import argparse
import json
import subprocess
import sys
from datetime import datetime, timezone

# Etiqueta que guarda uma máquina parada de propósito (investigação, por exemplo), com qualquer valor.
KEEP_TAG = "Guardar"
# Tempo sem mudança nos ponteiros antes de limpar. É o teto do job de deploy, que os troca no meio.
QUIET_HOURS = 2


class GuardError(Exception):
    """Mensagem segura para o log público."""


def aws(*args):
    done = subprocess.run(["aws", *args, "--output", "json"], check=False, text=True, capture_output=True)
    if done.returncode == 0:
        return json.loads(done.stdout) if done.stdout.strip() else {}
    code = done.stderr.partition("An error occurred (")[2].partition(")")[0] or "desconhecido"
    if code == "ParameterNotFound":
        return None
    raise GuardError(f"{args[0]} {args[1]}: {code}")


def parameter(name):
    found = aws("ssm", "get-parameter", "--name", name)
    return found["Parameter"]["Value"].strip() if found else ""


def pointer(name, now):
    """Máquina apontada pelo parâmetro e há quantas horas ele não muda."""
    found = aws("ssm", "get-parameter", "--name", name)
    try:
        changed_at = datetime.fromisoformat(found["Parameter"]["LastModifiedDate"].replace("Z", "+00:00"))
        return found["Parameter"]["Value"].strip(), (now - changed_at).total_seconds() / 3600
    except (TypeError, KeyError, AttributeError, ValueError):
        raise GuardError("não deu para ler a máquina atual ou a de rollback") from None


def protected_instances(args, now):
    pair = [pointer(args.current_instance_parameter, now), pointer(args.previous_instance_parameter, now)]
    ids = {instance_id for instance_id, _hours in pair}
    # Iguais: um deploy falhou depois do tráfego e a volta de verdade pode ser uma máquina fora dos ponteiros.
    if len(ids) != 2 or not all(instance_id.startswith("i-") for instance_id in ids):
        raise GuardError("a máquina atual e a de rollback não estão claras nos parâmetros")
    if min(hours for _instance_id, hours in pair) < QUIET_HOURS:
        return None
    return ids


# Mesma regra do scripts/deploy/blue-green-recovery.sh (#1979): congelada = há pedido e ele não é o liberado.
def frozen(args):
    released = parameter(args.deploy_freeze_released_parameter)
    request = parameter(args.deploy_freeze_parameter)
    if request in ("", "off"):
        return False
    if request == "on" or request.startswith("on:"):
        return request != released
    raise GuardError("pedido de congelamento inválido")


def stopped_instances(prefix, instance_id=None):
    only = ["--instance-ids", instance_id] if instance_id else []
    found = aws("ec2", "describe-instances", *only, "--filters", f"Name=tag:Name,Values={prefix}*",
                "Name=instance-state-name,Values=stopped")
    return [item for group in found.get("Reservations", []) for item in group["Instances"]]


def stopped_hours(instance, now):
    """Horas desde a parada, ou None quando a AWS não diz quando foi."""
    text = instance.get("StateTransitionReason", "").partition("(")[2].partition(" GMT)")[0]
    try:
        stopped_at = datetime.strptime(text, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return None
    return (now - stopped_at).total_seconds() / 3600


def candidates(args, now, instance_id=None):
    protected = protected_instances(args, now)
    if protected is None:
        print(f"Houve deploy ou rollback há menos de {QUIET_HOURS} h: nada a limpar agora.")
        return []
    found = []
    for instance in stopped_instances(args.name_prefix, instance_id):
        if instance["InstanceId"] in protected or any(tag["Key"] == KEEP_TAG for tag in instance.get("Tags", [])):
            continue
        hours = stopped_hours(instance, now)
        if hours is not None and hours >= args.min_stopped_hours:
            found.append((instance, hours))
    return found


def run(args, now):
    found = candidates(args, now)
    print(f"Máquinas esquecidas: {len(found)}")
    for instance, hours in found:
        print(f"- criada em {instance['LaunchTime'][:16]}, parada há {hours:.0f} h")
    if args.mode != "cleanup":
        return

    for instance, _hours in found:
        instance_id = instance["InstanceId"]
        # Relidos a cada uma: um rollback pode ter congelado a produção ou religado esta máquina no meio da limpeza.
        if frozen(args):
            print("::warning::Produção congelada por um rollback: a limpeza parou aqui.")
            return
        if not candidates(args, now, instance_id):
            print("Uma delas não é mais candidata: fica.")
            continue
        aws("ec2", "terminate-instances", "--instance-ids", instance_id)
        print(f"Terminada a que foi criada em {instance['LaunchTime'][:16]}.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["inventory", "cleanup"], default="inventory")
    parser.add_argument("--min-stopped-hours", type=float, default=24)
    parser.add_argument("--name-prefix", required=True)
    parser.add_argument("--current-instance-parameter", required=True)
    parser.add_argument("--previous-instance-parameter", required=True)
    parser.add_argument("--deploy-freeze-parameter", required=True)
    parser.add_argument("--deploy-freeze-released-parameter", required=True)
    args = parser.parse_args()
    if args.min_stopped_hours < 24:
        parser.error("o mínimo é 24 horas parada")
    try:
        run(args, datetime.now(timezone.utc))
    except GuardError as error:
        print(f"::error::Limpeza interrompida: {error}")
        sys.exit(1)


if __name__ == "__main__":
    main()
