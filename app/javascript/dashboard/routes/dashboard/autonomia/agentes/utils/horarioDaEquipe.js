import {
  diaValido,
  diasDaCaixa,
  paraWorkingHours,
} from 'dashboard/routes/dashboard/settings/inbox/components/horarioDoCanal';

// #3505 — o horário da equipe (as pessoas) que a corretora escolhe para o agente. Mesmo formato e mesmos dias do
// horário da caixa (horarioDoCanal.js): o servidor guarda os 7 dias como `working_hours` (Autonomia::Agents::
// HorarioDaEquipe). Sem nada guardado, a tela começa em seg. a sex., 09:00 às 18:00.

// O que o servidor guardou (ou nada) -> os 7 dias da tela ({ dia, ligado, diaTodo, abre, fecha }).
export const diasDaEquipe = horario =>
  diasDaCaixa({ working_hours: Array.isArray(horario) ? horario : [] });

// Os 7 dias da tela -> o que o servidor lê.
export const horarioParaOServidor = dias => paraWorkingHours(dias);

export const temDiaAberto = dias => dias.some(dia => dia.ligado);

export const horarioValido = dias =>
  temDiaAberto(dias) && dias.every(diaValido);

// A semana como a corretora lê: de segunda a domingo.
export const ORDEM_DA_SEMANA = [1, 2, 3, 4, 5, 6, 0];
const ORDEM = ORDEM_DA_SEMANA;

const horasDe = dia => (dia.diaTodo ? 'todo' : `${dia.abre}-${dia.fecha}`);

// Dias abertos em sequência com as mesmas horas viram um grupo: [{ dias: [1..5], diaTodo, abre, fecha }].
export const gruposDoHorario = dias => {
  const abertos = ORDEM.map(numero =>
    dias.find(dia => dia.dia === numero)
  ).filter(dia => dia?.ligado);
  return abertos.reduce((grupos, dia) => {
    const ultimo = grupos[grupos.length - 1];
    const vizinho =
      ultimo &&
      ORDEM.indexOf(ultimo.dias[ultimo.dias.length - 1]) + 1 ===
        ORDEM.indexOf(dia.dia);
    if (vizinho && horasDe(ultimo) === horasDe(dia)) {
      ultimo.dias.push(dia.dia);
      return grupos;
    }
    return [
      ...grupos,
      {
        dias: [dia.dia],
        diaTodo: dia.diaTodo,
        abre: dia.abre,
        fecha: dia.fecha,
      },
    ];
  }, []);
};

// Um texto por grupo de dias com as mesmas horas, por extenso: ["segunda a sexta, das 09:00 às 18:00", "sábado, das
// 09:00 às 12:00"], com os textos do i18n (`ns` = AGENTS.CONTRATADOS.HORARIO). Quem mostra põe um por linha e a
// primeira letra em maiúscula. Lista vazia sem horário.
export const resumoDoHorario = (t, ns, horario) => {
  if (!Array.isArray(horario) || !horario.length) return [];
  const dia = numero => t(`${ns}.NOME_DO_DIA.D${numero}`);
  return gruposDoHorario(diasDaEquipe(horario)).map(grupo => {
    const { dias } = grupo;
    let nomes = dia(dias[0]);
    if (dias.length === ORDEM.length) {
      nomes = t(`${ns}.TODOS_OS_DIAS`);
    } else if (dias.length === 2) {
      nomes = t(`${ns}.DOIS_DIAS`, {
        primeiro: dia(dias[0]),
        ultimo: dia(dias[1]),
      });
    } else if (dias.length > 2) {
      nomes = t(`${ns}.DE_A`, {
        primeiro: dia(dias[0]),
        ultimo: dia(dias[dias.length - 1]),
      });
    }
    const horas = grupo.diaTodo
      ? t(`${ns}.O_DIA_TODO`)
      : t(`${ns}.DAS_AS`, { abre: grupo.abre, fecha: grupo.fecha });
    return t(`${ns}.GRUPO`, { dias: nomes, horas });
  });
};
