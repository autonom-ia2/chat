// #3508 — para onde a página da chave da OpenAI volta depois de salvar: a conversa da
// ligação (?voltar=<número da conversa>), a página Ligações (?voltar=ligacoes) ou outra tela do
// próprio painel, da mesma conta (?voltar=/app/accounts/<conta>/..., #3530: a linha "Ligações" do agente). Qualquer outro
// valor não volta para lugar nenhum: a pessoa fica na página, com a chave salva.
export const CAMINHO_DO_PAINEL = '/app/accounts/';
export const VOLTAR_PARA_LIGACOES = 'ligacoes';

export const voltarDaChave = (voltar, accountId) => {
  if (voltar === VOLTAR_PARA_LIGACOES) {
    return {
      tipo: VOLTAR_PARA_LIGACOES,
      rota: { name: 'calls_dashboard_index', params: { accountId } },
    };
  }
  if (typeof voltar !== 'string') return null;
  // Só a própria conta: um link de outra conta não leva a pessoa para lá depois de salvar.
  if (voltar.startsWith(`${CAMINHO_DO_PAINEL}${accountId}/`)) {
    return { tipo: 'caminho', rota: voltar };
  }
  const conversa = Number(voltar);
  if (!Number.isInteger(conversa) || conversa <= 0) return null;
  if (String(conversa) !== String(voltar)) return null;
  return {
    tipo: 'conversa',
    conversa,
    rota: {
      name: 'inbox_conversation',
      params: { accountId, conversation_id: conversa },
    },
  };
};
