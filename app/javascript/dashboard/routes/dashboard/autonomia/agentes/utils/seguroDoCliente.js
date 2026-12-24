// #4066 — a opção "Responder sobre o seguro do cliente" de cada agente, lida de `agente.seguro_do_cliente` (o servidor só
// manda na conta que tem a opção e no agente que pode tê-la: Autonomia::Agents::OpcaoDoSeguro).
// Um passo por vez: primeiro os seguros, depois o WhatsApp oficial.
export const CHAVE_DO_SEGURO = 'responde_sobre_o_seguro';

export const FALTA = {
  SEGUROS: 'seguros',
  // Há WhatsApp oficial na conta, e o agente não atende nele.
  CANAL: 'canal',
  // Não há WhatsApp oficial na conta.
  CONECTAR: 'conectar',
};

// O que falta para a opção ligada funcionar, ou '' (desligada ou funcionando).
export const oQueFalta = seguro => {
  if (!seguro?.ligado) return '';
  if (!seguro.tem_seguros) return FALTA.SEGUROS;
  if (seguro.atende_no) return '';
  return seguro.oficiais?.length ? FALTA.CANAL : FALTA.CONECTAR;
};

// A faixa em cima da conversa do teste: o seguro ali é inventado (Carteira::SeguroDeExemplo).
export const faixaDoExemplo = t => ({
  de: 'aviso',
  icone: 'i-lucide-shield-check',
  texto: t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.EXEMPLO'),
});

// O nome do canal escolhido em que o agente não responde sobre o seguro, ou '' (opção desligada, nada escolhido ou canal
// oficial).
export const canalSemSeguro = (seguro, canais, inboxId) => {
  if (!seguro?.ligado || !inboxId) return '';
  if (seguro.oficiais?.some(oficial => oficial.id === inboxId)) return '';
  return (canais || []).find(canal => canal.inbox_id === inboxId)?.name || '';
};
