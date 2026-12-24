// #4143 — o lembrete da renovação ao cliente (30, 15 e 7 dias antes do fim), em
// "Ajustar renovações". Regras puras do cartão. O que o servidor manda em
// `aviso` (Carteira::Renovacao::AvisoAoCliente::Tela):
//   { ligado, caixaId, caixas: [{ id, nome }], mensagens: [{ dias, texto }],
//     botoes: [texto], nestaSemana, caiu, emAnalise, recusado, autorizacao }
// `botoes`: os que o cliente recebe embaixo da mensagem no WhatsApp oficial.
// `nestaSemana`: quantos seguros entram no lembrete até daqui a 7 dias.
// `autorizacao` só vem quando falta autorizar o custo no WhatsApp escolhido:
//   { marca, preco, lembretes, exemplo, texto, versao, pode, pedida }
export const SITUACAO = {
  SEM_WHATSAPP: 'sem_whatsapp',
  DESLIGADO: 'desligado',
  CAIU: 'caiu',
  AUTORIZAR: 'autorizar',
  PEDIR_AUTORIZACAO: 'pedir_autorizacao',
  RECUSADO: 'recusado',
  EM_ANALISE: 'em_analise',
  LIGADO: 'ligado',
};

// Ligado, o que impede de sair vem primeiro.
export const situacaoDoAviso = ({
  ligado,
  caixas,
  caiu,
  autorizacao,
  recusado,
  emAnalise,
}) => {
  if (!caixas.length) return SITUACAO.SEM_WHATSAPP;
  if (!ligado) return SITUACAO.DESLIGADO;
  if (caiu) return SITUACAO.CAIU;
  if (autorizacao) {
    return autorizacao.pode ? SITUACAO.AUTORIZAR : SITUACAO.PEDIR_AUTORIZACAO;
  }
  if (recusado) return SITUACAO.RECUSADO;
  return emAnalise ? SITUACAO.EM_ANALISE : SITUACAO.LIGADO;
};
