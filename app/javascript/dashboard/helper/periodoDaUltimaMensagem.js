// #3901 — o filtro "Última mensagem" da lista de conversas. O período é um destes:
// "qualquer" (sem filtro), "hoje", "7" e "30" (os últimos N dias, contando hoje), que andam
// com o calendário e ficam guardados por pessoa, ou { de, ate } (aaaa-mm-dd), escolhido à mão,
// que vale só até a pessoa sair da tela. Tudo no fuso em que o painel mostra as datas
// (fusoDaConta), o mesmo que vai ao servidor (ConversaCanal::ConversationFinderComUltimaMensagem).
import { diaDaMensagem } from 'dashboard/components-next/conversa-canal/dataDaConversa';

export const PERIODO = {
  QUALQUER: 'qualquer',
  HOJE: 'hoje',
  SETE: '7',
  TRINTA: '30',
};
// Os que ficam guardados: andam com o calendário.
export const PERIODOS_GUARDADOS = [PERIODO.HOJE, PERIODO.SETE, PERIODO.TRINTA];

const DIA_EM_MS = 86400000;

// "aaaa-mm-dd" menos N dias, sem fuso (a conta é só de calendário).
export const diaAntes = (dia, dias) =>
  new Date(Date.parse(dia) - dias * DIA_EM_MS).toISOString().slice(0, 10);

export const periodoPersonalizado = periodo =>
  Boolean(periodo && typeof periodo === 'object' && periodo.de && periodo.ate);

export const periodoLigado = periodo =>
  periodoPersonalizado(periodo) || PERIODOS_GUARDADOS.includes(periodo);

// { de, ate } do período em dias (aaaa-mm-dd), ou null sem filtro. `agora` em segundos.
export const intervaloDoPeriodo = (periodo, agora, fuso) => {
  if (periodoPersonalizado(periodo)) {
    return periodo.de <= periodo.ate
      ? { de: periodo.de, ate: periodo.ate }
      : { de: periodo.ate, ate: periodo.de };
  }
  if (!PERIODOS_GUARDADOS.includes(periodo)) return null;
  const hoje = diaDaMensagem(agora, fuso);
  const voltar = periodo === PERIODO.HOJE ? 0 : Number(periodo) - 1;
  return { de: diaAntes(hoje, voltar), ate: hoje };
};

// Quando (em segundos) foi a última mensagem do cliente ou do atendente: sem atividade e sem nota interna, como o
// servidor filtra (Message.chat). Olha as mensagens que o painel já tem e a última que a API mandou; null se nenhuma
// delas conta. A provisória (envio ainda sem resposta, id uuid) não conta: pode nunca chegar ao servidor.
export const contaComoMensagem = m =>
  Boolean(m) && Number.isInteger(m.id) && m.message_type !== 2 && !m.private;
export const ultimaMensagemEm = chat => {
  const datas = [...(chat.messages || []), chat.last_non_activity_message]
    .filter(contaComoMensagem)
    .map(m => m.created_at);
  return datas.length ? Math.max(...datas) : null;
};

// A última mensagem da conversa (timestamp, em segundos) cai no intervalo?
export const noIntervalo = (timestamp, intervalo, fuso) => {
  if (!intervalo) return true;
  if (!timestamp) return false;
  const dia = diaDaMensagem(timestamp, fuso);
  return dia >= intervalo.de && dia <= intervalo.ate;
};

// "7/12" de um dia aaaa-mm-dd, como se escreve à mão.
export const diaCurto = dia =>
  `${Number(dia.slice(8, 10))}/${Number(dia.slice(5, 7))}`;
