// #2898 — os ajustes das renovações na demonstração: o que a conta fictícia
// escolheu e os funis que ela tem. Só é carregado no ambiente de
// desenvolvimento. O que é salvo fica na memória deste módulo e
// some ao recarregar a página.
import { AJUSTES_PADRAO } from '../carteira/ajustesDaRenovacao';

// Funis e etapas inventados, de uma conta qualquer.
export const FUNIS_DA_DEMO = [
  {
    id: 1,
    nome: 'Renovação',
    etapas: [
      { id: 11, nome: 'A vencer' },
      { id: 12, nome: 'Em conversa' },
      { id: 13, nome: 'Proposta enviada' },
    ],
  },
  {
    id: 2,
    nome: 'Vendas',
    etapas: [
      { id: 21, nome: 'Novo contato' },
      { id: 22, nome: 'Em conversa' },
      { id: 23, nome: 'Proposta' },
    ],
  },
];
// A conta cheia já escolheu onde ficam as renovações.
const ESCOLHA_DA_DEMO = Object.freeze({
  ...AJUSTES_PADRAO,
  funilId: 1,
  etapaId: 11,
});

// #4143 — o lembrete ao cliente na demonstração: os textos são os do servidor
// (Whatsapp::Templates::Finalidades::RenovacaoAviso), com um seguro inventado.
const MENSAGENS_DA_DEMO = [
  {
    dias: 30,
    texto:
      'Olá, Ana! Aqui é da equipe Corretora Exemplo. O seu seguro auto da Porto vale até 20/01/2027. Quer renovar? Responda por aqui que a gente cuida.',
  },
  {
    dias: 15,
    texto:
      'Olá, Ana! Aqui é da equipe Corretora Exemplo. O seu seguro auto da Porto vale até 20/01/2027. Quer que a gente cuide da renovação? É só responder. Se já renovou, está tudo certo.',
  },
  {
    dias: 7,
    texto:
      'Olá, Ana! Aqui é da equipe Corretora Exemplo. Falta pouco: o seu seguro auto da Porto vale até 20/01/2027. Quer renovar? Responda por aqui. Se já renovou, está tudo certo.',
  },
];
const AVISO_DA_DEMO = Object.freeze({
  ligado: false,
  caixaId: 1,
  caixas: [{ id: 1, nome: 'WhatsApp da corretora' }],
  mensagens: MENSAGENS_DA_DEMO,
  botoes: [],
  nestaSemana: 2,
  caiu: false,
  emAnalise: false,
  recusado: false,
  autorizacao: null,
});
let aviso = AVISO_DA_DEMO;
export const avisoDaDemo = () => aviso;
export const mudarAvisoNaDemo = ({
  ligado = aviso.ligado,
  caixaId = aviso.caixaId,
}) => {
  aviso = { ...aviso, ligado, caixaId };
  return aviso;
};

let guardados = null;

export const esquecerAjustesDaDemo = () => {
  guardados = null;
  aviso = AVISO_DA_DEMO;
};

// `semEscolha`: a conta que ainda não escolheu o funil (a que não tem seguros).
export const ajustesDaDemo = (semEscolha = false) =>
  guardados ?? (semEscolha ? AJUSTES_PADRAO : ESCOLHA_DA_DEMO);

// Alguém já salvou os ajustes nesta visita: a escolha que vale é a salva.
export const salvouNaDemo = () => guardados !== null;

export const salvarAjustesNaDemo = novos => {
  guardados = { ...novos };
  return guardados;
};
