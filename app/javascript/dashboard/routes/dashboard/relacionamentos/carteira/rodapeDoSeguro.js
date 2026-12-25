// #2897 — o que vai no rodapé da gaveta do seguro e o que vai no "⋯". Função
// pura: devolve os nomes; quem desenha traduz e liga cada nome à ação. O rodapé
// tem um botão azul só: "Ver PDF" quando o seguro tem o PDF guardado, "Guardar
// o PDF" quando falta e o seguro ainda vale. "Corrigir" fica ao lado e o resto
// mora no "⋯". No seguro vencido ou cancelado sem PDF não há botão azul:
// guardar o PDF deixa de ser o próximo passo e vai para o "⋯".
// Quem só pode ver a pessoa (`podeEditar` falso) não tem o que mude o seguro:
// fica só "Ver PDF", e só quando há PDF.
// #2898 — a renovação muda o próximo passo. Com a renovação aberta, o azul é
// "Renovou" e ao lado fica "Não renovou"; o PDF e o "Corrigir" vão para o "⋯".
// Depois de renovar, o azul é "Guardar a apólice nova", até ela existir. E toda
// renovação que terminou ganha "Desfazer" no "⋯", sem prazo. No seguro
// cancelado o servidor não desfaz a renovação (o cancelamento a fechou): o
// "Desfazer" dela só volta depois de desfazer o cancelamento.
// "Renovou", "Não renovou" e o "Desfazer" fecham ou reabrem o card da
// renovação: só aparecem para quem enxerga esse card (`renovacao.cardId`).
// Para quem não enxerga, a renovação é só leitura
// (carteira/situacaoDaRenovacao.js) e o rodapé é o de um seguro comum.
// #2899 (E6.5) — o seguro de outra corretora (`deFora`) não se cancela: no
// lugar de "Marcar como cancelado", o "⋯" tem "Apagar este seguro", em
// vermelho (a gaveta pergunta antes).
// #3057 — o seguro que vence logo (ativo e termina em até 30 dias,
// carteira/tomDoSelo.js) e não tem renovação aberta pede uma conversa com o
// cliente: o azul é "Conversar com {nome}" e o PDF fica ao lado ("Ver PDF", ou
// "Guardar o PDF" quando falta). "Corrigir" desce para o "⋯". Quem só pode ver
// a pessoa também conversa (falar não muda o seguro), e o PDF fica ao lado
// quando há. Só onde a gaveta pode conversar (`podeConversar`).
// #3057 (2ª rodada) — com a renovação aberta e a proposta da cotação pronta
// para sair (`podeEnviar`, carteira/cotacaoDaRenovacao.js#podeEnviarProposta),
// o próximo passo é mandá-la: o azul é "Enviar proposta" (que pergunta antes),
// "Renovou" fica ao lado e "Não renovou" desce para o "⋯".
// #4066 — com o PDF diferente do cadastro (`caso`, carteira/pdfParaConferir.js)
// o próximo passo é conferir, e o azul resolve: "Usar o que está no PDF",
// "Guardar a apólice nova" (o PDF é da renovação), "É a apólice" (a leitura ficou
// em dúvida; #4222) ou "Trocar o PDF" (o PDF não é deste seguro). A ação do dia
// (conversar, dizer se renovou) desce para o começo do "⋯". A exceção é quem não veio da fila de
// conferir (`naFila`) e tem uma ação do dia: o rodapé fica o de sempre e "Usar o
// que está no PDF" vai para dentro do aviso (`usarNoAviso`). Conferido, quem
// está na fila e ainda tem outro (`temProximo`) ganha "Conferir o próximo". Quem
// não pode guardar a apólice nova (`semPermissao`) também: não há o que tentar
// de novo ali. E ninguém fica preso num PDF que não resolve agora: "Conferir o
// próximo" fica ao lado do azul quando só trocar o PDF resolve, e no começo do
// "⋯" nos outros casos.
import {
  diasParaTerminar,
  estaValendo,
  renovacaoAberta,
  seloDoSeguro,
} from '../fonte/selosDoSeguro';
import {
  faltaApoliceNova,
  renovacaoSoDeLeitura,
  terminou,
} from './situacaoDaRenovacao';
import { CASOS } from './pdfParaConferir';
import { venceLogo } from './tomDoSelo';

export const DO_RODAPE = {
  CONVERSAR: 'CONVERSAR',
  ENVIAR_PROPOSTA: 'ENVIAR_PROPOSTA',
  VER_PDF: 'VER_PDF',
  GUARDAR_PDF: 'GUARDAR_PDF',
  GUARDAR_OUTRO_PDF: 'GUARDAR_OUTRO_PDF',
  APAGAR_PDF: 'APAGAR_PDF',
  CORRIGIR: 'CORRIGIR',
  MARCAR_CANCELADO: 'MARCAR_CANCELADO',
  DESFAZER_CANCELAMENTO: 'DESFAZER_CANCELAMENTO',
  RENOVOU: 'RENOVOU',
  NAO_RENOVOU: 'NAO_RENOVOU',
  GUARDAR_APOLICE_NOVA: 'GUARDAR_APOLICE_NOVA',
  DESFAZER_RENOVACAO: 'DESFAZER_RENOVACAO',
  APAGAR_DE_FORA: 'APAGAR_DE_FORA',
  USAR_O_PDF: 'USAR_O_PDF',
  MANTER_O_CADASTRO: 'MANTER_O_CADASTRO',
  PDF_CERTO: 'PDF_CERTO',
  E_A_APOLICE: 'E_A_APOLICE',
  GUARDAR_NOVA_DO_PDF: 'GUARDAR_NOVA_DO_PDF',
  CONFERIR_PROXIMO: 'CONFERIR_PROXIMO',
};

// O que não tem volta fácil aparece em vermelho no "⋯".
export const DESTRUTIVOS = [
  DO_RODAPE.APAGAR_PDF,
  DO_RODAPE.MARCAR_CANCELADO,
  DO_RODAPE.APAGAR_DE_FORA,
];

const cancelarOuDesfazer = seguro => {
  if (seguro.deFora) return DO_RODAPE.APAGAR_DE_FORA;
  return seguro.canceladoEm
    ? DO_RODAPE.DESFAZER_CANCELAMENTO
    : DO_RODAPE.MARCAR_CANCELADO;
};

const azulDe = (seguro, valendo) => {
  if (seguro.temPdf) return DO_RODAPE.VER_PDF;
  return valendo ? DO_RODAPE.GUARDAR_PDF : null;
};

const doPdfNoMenu = (seguro, valendo) => {
  if (seguro.temPdf) return [DO_RODAPE.GUARDAR_OUTRO_PDF, DO_RODAPE.APAGAR_PDF];
  return valendo ? [] : [DO_RODAPE.GUARDAR_PDF];
};

// Quando o azul é da renovação, tudo do PDF mora no "⋯": ver, guardar, trocar
// e apagar.
const pdfNoMenuInteiro = seguro =>
  seguro.temPdf
    ? [DO_RODAPE.VER_PDF, DO_RODAPE.GUARDAR_OUTRO_PDF, DO_RODAPE.APAGAR_PDF]
    : [DO_RODAPE.GUARDAR_PDF];

// Com "Não renovou" ao lado do azul, "Corrigir" também desce para o "⋯".
const pdfECorrigirNoMenu = seguro => {
  const [primeiro, ...resto] = pdfNoMenuInteiro(seguro);
  return [primeiro, DO_RODAPE.CORRIGIR, ...resto];
};

// Vence logo e ninguém está cuidando da renovação: hora de conversar.
const pedeConversa = (seguro, agora) =>
  !renovacaoAberta(seguro) &&
  venceLogo(seloDoSeguro(seguro, agora), diasParaTerminar(seguro, agora));

const rodapeDeSempre = (
  seguro,
  {
    podeEditar = true,
    podeConversar = false,
    podeEnviar = false,
    agora = Date.now(),
  } = {}
) => {
  const conversa = podeConversar && pedeConversa(seguro, agora);
  if (!podeEditar) {
    const pdf = seguro.temPdf ? DO_RODAPE.VER_PDF : null;
    return conversa
      ? { azul: DO_RODAPE.CONVERSAR, secundario: pdf, menu: [] }
      : { azul: pdf, secundario: null, menu: [] };
  }
  const valendo = estaValendo(seguro, agora);
  const fimDoMenu = cancelarOuDesfazer(seguro);
  const mexeNaRenovacao = !seguro.canceladoEm && !renovacaoSoDeLeitura(seguro);
  if (renovacaoAberta(seguro) && mexeNaRenovacao && podeEnviar) {
    return {
      azul: DO_RODAPE.ENVIAR_PROPOSTA,
      secundario: DO_RODAPE.RENOVOU,
      menu: [DO_RODAPE.NAO_RENOVOU, ...pdfECorrigirNoMenu(seguro), fimDoMenu],
    };
  }
  if (renovacaoAberta(seguro) && mexeNaRenovacao) {
    return {
      azul: DO_RODAPE.RENOVOU,
      secundario: DO_RODAPE.NAO_RENOVOU,
      menu: [...pdfECorrigirNoMenu(seguro), fimDoMenu],
    };
  }
  const desfazer =
    terminou(seguro) && mexeNaRenovacao ? [DO_RODAPE.DESFAZER_RENOVACAO] : [];
  // Renovou e a apólice nova ainda não foi guardada: guardar é o próximo passo.
  const guardaANova = faltaApoliceNova(seguro) && !seguro.canceladoEm;
  const doPdf = guardaANova
    ? pdfNoMenuInteiro(seguro)
    : doPdfNoMenu(seguro, valendo);
  if (conversa && !guardaANova) {
    const [pdfAoLado, ...pdfNoMenu] = pdfNoMenuInteiro(seguro);
    return {
      azul: DO_RODAPE.CONVERSAR,
      secundario: pdfAoLado,
      menu: [DO_RODAPE.CORRIGIR, ...pdfNoMenu, ...desfazer, fimDoMenu],
    };
  }
  return {
    azul: guardaANova
      ? DO_RODAPE.GUARDAR_APOLICE_NOVA
      : azulDe(seguro, valendo),
    secundario: DO_RODAPE.CORRIGIR,
    menu: [...doPdf, ...desfazer, fimDoMenu],
  };
};

// O que a pessoa faz hoje por este seguro, na ordem em que aparece.
const DO_DIA = [
  DO_RODAPE.ENVIAR_PROPOSTA,
  DO_RODAPE.CONVERSAR,
  DO_RODAPE.GUARDAR_APOLICE_NOVA,
  DO_RODAPE.RENOVOU,
  DO_RODAPE.NAO_RENOVOU,
];
// A ordem do "⋯" enquanto a pessoa confere os PDFs.
const ORDEM_DO_MENU = [
  DO_RODAPE.CONFERIR_PROXIMO,
  ...DO_DIA,
  DO_RODAPE.VER_PDF,
  DO_RODAPE.GUARDAR_PDF,
  DO_RODAPE.GUARDAR_OUTRO_PDF,
  DO_RODAPE.MANTER_O_CADASTRO,
  DO_RODAPE.CORRIGIR,
  DO_RODAPE.APAGAR_PDF,
  DO_RODAPE.DESFAZER_RENOVACAO,
  DO_RODAPE.DESFAZER_CANCELAMENTO,
  DO_RODAPE.MARCAR_CANCELADO,
  DO_RODAPE.APAGAR_DE_FORA,
];
const noMenu = (itens, fora = []) =>
  ORDEM_DO_MENU.filter(item => itens.includes(item) && !fora.includes(item));

const ehDoDia = item => DO_DIA.includes(item);
const tudoDe = ({ azul, secundario, menu }) => [azul, secundario, ...menu];

const BOTOES_DE_CONFERIR = {
  [CASOS.IGUAL]: [DO_RODAPE.USAR_O_PDF, DO_RODAPE.GUARDAR_OUTRO_PDF],
  [CASOS.RENOVACAO]: [
    DO_RODAPE.GUARDAR_NOVA_DO_PDF,
    DO_RODAPE.GUARDAR_OUTRO_PDF,
  ],
  [CASOS.OUTRO]: [DO_RODAPE.GUARDAR_OUTRO_PDF, DO_RODAPE.PDF_CERTO],
  [CASOS.NUMERO]: [DO_RODAPE.GUARDAR_OUTRO_PDF, null],
  [CASOS.NAO_E_APOLICE]: [DO_RODAPE.E_A_APOLICE, DO_RODAPE.GUARDAR_OUTRO_PDF],
};
// Só nestes o cadastro pode ficar como está.
const DEIXA_MANTER = [CASOS.IGUAL, CASOS.RENOVACAO];

const rodapeDeConferir = (
  deSempre,
  { caso, naFila, vaiAoProximo, semPermissao }
) => {
  const manter = DEIXA_MANTER.includes(caso)
    ? [DO_RODAPE.MANTER_O_CADASTRO]
    : [];
  if (caso === CASOS.IGUAL && !naFila && ehDoDia(deSempre.azul)) {
    return {
      ...deSempre,
      menu: noMenu([...deSempre.menu, ...manter]),
      usarNoAviso: true,
    };
  }
  const proximo = vaiAoProximo ? DO_RODAPE.CONFERIR_PROXIMO : null;
  const [doCaso, aoLado] = BOTOES_DE_CONFERIR[caso];
  const azul = (semPermissao && proximo) || doCaso;
  const secundario = aoLado ?? proximo;
  // "Ver PDF" fica no aviso. No PDF da renovação, o azul já guarda a nova.
  const fora = [doCaso, azul, secundario, DO_RODAPE.VER_PDF];
  if (caso === CASOS.RENOVACAO) fora.push(DO_RODAPE.GUARDAR_APOLICE_NOVA);
  return {
    azul,
    secundario,
    menu: noMenu([proximo, ...tudoDe(deSempre), ...manter], fora),
  };
};

const rodapeDoProximo = deSempre => {
  const secundario = ehDoDia(deSempre.azul)
    ? deSempre.azul
    : DO_RODAPE.CORRIGIR;
  return {
    azul: DO_RODAPE.CONFERIR_PROXIMO,
    secundario,
    menu: noMenu(tudoDe(deSempre), [secundario]),
  };
};

export const rodapeDoSeguro = (
  seguro,
  {
    caso = '',
    naFila = false,
    temProximo = false,
    semPermissao = false,
    ...opcoes
  } = {}
) => {
  const deSempre = rodapeDeSempre(seguro, opcoes);
  if (opcoes.podeEditar === false) return deSempre;
  const vaiAoProximo = naFila && temProximo;
  if (caso) {
    return rodapeDeConferir(deSempre, {
      caso,
      naFila,
      vaiAoProximo,
      semPermissao,
    });
  }
  return vaiAoProximo ? rodapeDoProximo(deSempre) : deSempre;
};
