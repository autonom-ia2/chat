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

const anoNoFuso = (data, fuso) =>
  new Intl.DateTimeFormat('en', { year: 'numeric', timeZone: fuso }).format(
    data
  );

// "2 de outubro"; de outro ano, "2 de outubro de 2025", com espaços que não quebram (a data não se parte no celular).
// No fuso da caixa (o dia de quem atende, não o do navegador);
// fuso que o navegador não conhece fica com o do navegador. Data que não se lê: vazio.
export const dataDaConexao = (
  iso,
  { idioma, hoje = new Date(), fuso } = {}
) => {
  const data = new Date(iso || '');
  if (Number.isNaN(data.getTime())) return '';
  let timeZone = fuso || undefined;
  try {
    anoNoFuso(data, timeZone);
  } catch {
    timeZone = undefined;
  }
  const mesmoAno = anoNoFuso(data, timeZone) === anoNoFuso(hoje, timeZone);
  return new Intl.DateTimeFormat(String(idioma || 'pt-BR').replace('_', '-'), {
    day: 'numeric',
    month: 'long',
    timeZone,
    ...(mesmoAno ? {} : { year: 'numeric' }),
  })
    .format(data)
    .replaceAll(' ', '\u00a0');
};

// A segunda linha, embaixo da conta: a chave do texto e os valores. Com a pessoa, "Conectada por Bruno Lima em…"; quem
// saiu da conta, "… por alguém que saiu da equipe"; sem o dado, nada (a linha não existe).
export const fraseDaConexao = ({ quem, idioma, hoje, fuso }) => {
  const data = dataDaConexao(quem?.em, { idioma, hoje, fuso });
  if (!quem || !data) return null;
  if (quem.na_equipe && quem.nome) {
    return { chave: 'POR', valores: { pessoa: quem.nome, data } };
  }
  return { chave: 'POR_QUEM_SAIU', valores: { data } };
};
