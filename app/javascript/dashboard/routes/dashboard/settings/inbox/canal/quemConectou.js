// #3717 — a conta ligada do Instagram e o robô do Telegram em "Para quem cuida da tecnologia", com quem conectou e
// quando. O dado vem do histórico de auditoria, na caixa aberta (GET da caixa, `quem_conectou`). Canal de antes do
// histórico, ou criado sem pessoa, mostra só a conta: nunca um nome inventado.
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const comArroba = nome => {
  if (!nome) return '';
  return nome.startsWith('@') ? nome : `@${nome}`;
};

// A conta que o canal usa lá fora: o perfil do Instagram ou o robô do Telegram. Outros canais: nada.
export const contaLigada = caixa => {
  const tipo = caixa?.channel_type;
  let conta = '';
  if (tipo === INBOX_TYPES.INSTAGRAM) conta = comArroba(caixa.provider_name);
  if (tipo === INBOX_TYPES.TELEGRAM) conta = comArroba(caixa.bot_name);
  if (!conta) return null;
  return {
    tipo: tipo === INBOX_TYPES.INSTAGRAM ? 'INSTAGRAM' : 'TELEGRAM',
    conta,
  };
};

// "2 de outubro"; de outro ano, "2 de outubro de 2025". Data que não se lê: vazio.
export const dataDaConexao = (iso, idioma, hoje = new Date()) => {
  const data = new Date(iso || '');
  if (Number.isNaN(data.getTime())) return '';
  return new Intl.DateTimeFormat(String(idioma || 'pt-BR').replace('_', '-'), {
    day: 'numeric',
    month: 'long',
    ...(data.getFullYear() === hoje.getFullYear() ? {} : { year: 'numeric' }),
  }).format(data);
};

// A chave do texto e os valores: com a pessoa, "por Bruno Lima"; quem saiu da conta, "por alguém que não está mais na
// equipe"; sem o dado, só a conta (chave nula).
export const fraseDaConexao = ({ conta, quem, idioma, hoje }) => {
  const data = dataDaConexao(quem?.em, idioma, hoje);
  if (!quem || !data) return { chave: null, valores: { conta } };
  if (quem.na_equipe && quem.nome) {
    return { chave: 'POR', valores: { conta, pessoa: quem.nome, data } };
  }
  return { chave: 'POR_QUEM_SAIU', valores: { conta, data } };
};
