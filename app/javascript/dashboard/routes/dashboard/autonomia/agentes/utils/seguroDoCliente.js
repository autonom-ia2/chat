// #4066 — a opção "Responder sobre o seguro do cliente" de cada agente, lida de `agente.seguro_do_cliente` (o servidor só
// manda na conta que tem a opção e no agente que pode tê-la: Autonomia::Agents::OpcaoDoSeguro).
// Um passo por vez: primeiro os seguros, depois o WhatsApp (o oficial ou o do celular, #4147).
export const CHAVE_DO_SEGURO = 'responde_sobre_o_seguro';

export const FALTA = {
  SEGUROS: 'seguros',
  // Há WhatsApp na conta, e o agente não atende nele.
  CANAL: 'canal',
  // Não há WhatsApp na conta.
  CONECTAR: 'conectar',
  // O agente atende num WhatsApp que está desconectado.
  RECONECTAR: 'reconectar',
};

// Onde o agente atende, com a opção (`atende_no`): atendendo em mais de um WhatsApp, vale o conectado.
export const comOndeAtende = (seguro, conectado) => {
  const canais = seguro.atende_em || [];
  const funciona = canais.find(conectado);
  return {
    ...seguro,
    canais: seguro.canais || [],
    atende_no: funciona || canais[0] || null,
    desconectado: canais.length > 0 && !funciona,
  };
};

// O que falta para a opção ligada funcionar, ou '' (desligada ou funcionando).
export const oQueFalta = seguro => {
  if (!seguro?.ligado) return '';
  if (!seguro.tem_seguros) return FALTA.SEGUROS;
  if (seguro.atende_no) return seguro.desconectado ? FALTA.RECONECTAR : '';
  return seguro.canais?.length ? FALTA.CANAL : FALTA.CONECTAR;
};

// A faixa em cima da conversa do teste: o seguro ali é inventado (Carteira::SeguroDeExemplo).
export const faixaDoExemplo = t => ({
  de: 'aviso',
  icone: 'i-lucide-shield-check',
  texto: t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.EXEMPLO'),
});

// O nome do canal escolhido em que o agente não responde sobre o seguro, ou '' (opção desligada, nada escolhido ou um
// WhatsApp em que ela funciona).
export const canalSemSeguro = (seguro, canais, inboxId) => {
  if (!seguro?.ligado || !inboxId) return '';
  if (seguro.canais?.some(({ id }) => id === inboxId)) return '';
  return (canais || []).find(canal => canal.inbox_id === inboxId)?.name || '';
};
