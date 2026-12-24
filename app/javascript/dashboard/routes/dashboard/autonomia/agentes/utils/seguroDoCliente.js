// #4066 — a opção "Responder sobre o seguro do cliente" de cada agente, lida de `agente.seguro_do_cliente` (o servidor só
// manda na conta que tem a opção e no agente que pode tê-la: Autonomia::Agents::OpcaoDoSeguro).
// Um passo por vez: primeiro os seguros, depois o canal. Ela funciona no WhatsApp (o oficial ou o do celular), no Instagram, no
// Messenger, no site e no e-mail (#4147): são os `canais`, cada um com o tipo dele (`canal`).
export const CHAVE_DO_SEGURO = 'responde_sobre_o_seguro';

export const FALTA = {
  SEGUROS: 'seguros',
  // Há canal em que ela funciona, e o agente não atende em nenhum.
  CANAL: 'canal',
  // Não há canal em que ela funcione. Conectar o WhatsApp é o caminho: é onde o cliente está.
  CONECTAR: 'conectar',
  // Os canais em que ele atende com ela estão desconectados.
  RECONECTAR: 'reconectar',
};

export const ehWhatsapp = canal => canal?.canal === 'whatsapp';

// Entre os canais em que dá para colocar o agente, o WhatsApp vem primeiro.
export const preferidos = canais => {
  const whatsapps = canais.filter(ehWhatsapp);
  return whatsapps.length ? whatsapps : canais;
};

// Onde o agente atende, com a opção: `funciona_em`, os conectados; `atende_no`, o que a tela resolve quando nenhum está.
export const comOndeAtende = (seguro, conectado) => {
  const canais = seguro.atende_em || [];
  const funcionaEm = canais.filter(conectado);
  return {
    ...seguro,
    canais: seguro.canais || [],
    funciona_em: funcionaEm,
    atende_no: funcionaEm[0] || canais[0] || null,
    desconectado: canais.length > 0 && !funcionaEm.length,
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
// canal em que ela funciona).
export const canalSemSeguro = (seguro, canais, inboxId) => {
  if (!seguro?.ligado || !inboxId) return '';
  if (seguro.canais?.some(({ id }) => id === inboxId)) return '';
  return (canais || []).find(canal => canal.inbox_id === inboxId)?.name || '';
};
