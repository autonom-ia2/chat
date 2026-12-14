import { MAX_NOME, MAX_SOBRE } from '../constants/contratados';

// #3211 — a recusa do servidor no agente contratado (Tarefa 21, R14): 422 { error, code, campo }. A tela mostra o
// texto do i18n pelo `code` e destaca o `campo` (nulo = o formulário todo, como no `indisponivel`). Código que a tela
// não conhece: o texto do servidor; sem resposta (rede, 5xx): "tente de novo".
const TEXTO_DO_CODIGO = {
  marcador: t => t('AGENTS.CONTRATADOS.ERRO.MARCADOR'),
  indisponivel: t => t('AGENTS.CONTRATADOS.ERRO.INDISPONIVEL'),
  sem_chave_de_ia: t => t('AGENTS.CONTRATADOS.ERRO.SEM_CHAVE_DE_IA'),
  nome_agente: t =>
    t('AGENTS.CONTRATADOS.ERRO.NOME_AGENTE', { maximo: MAX_NOME }),
  nome_corretora: t =>
    t('AGENTS.CONTRATADOS.ERRO.NOME_CORRETORA', { maximo: MAX_NOME }),
  sobre_corretora: t =>
    t('AGENTS.CONTRATADOS.ERRO.SOBRE_CORRETORA', { maximo: MAX_SOBRE }),
  // #3505 — o horário da equipe (nenhum dia aberto, ou fecha antes de abrir). O botão é o "Salvar" da gaveta: no
  // contratar, o formulário troca este texto pelo dele, com "Contratar".
  horario_equipe: t =>
    t('AGENTS.CONTRATADOS.HORARIO.ERRO', {
      acao: t('AGENTS.CONTRATADOS.CORRETORA.SALVAR'),
    }),
  // #3505 — o jeito de atender fora dos dois valores.
  comportamento: t => t('AGENTS.CONTRATADOS.JEITO.ERRO'),
  acesso_incompleto: t => t('AGENTS.CONTRATADOS.ERRO.ACESSO_INCOMPLETO'),
  // #3273 — a comissão da corretora (só no fornecedor que tem comissão, a Justos).
  comissao_fora_da_faixa: t =>
    t('AGENTS.CONTRATADOS.ERRO.COMISSAO_FORA_DA_FAIXA'),
  acesso_pendente: t => t('AGENTS.CONTRATADOS.ERRO.ACESSO_PENDENTE'),
  // #3505 — a lista de perguntas que a tela mandou não bate mais com o catálogo do modelo (mudou no servidor).
  perguntas: t => t('AGENTS.CONTRATADOS.ERRO.PERGUNTAS'),
};

const STATUS_RECUSA = 422;

// -> { campo, texto, code }: `campo` é o nome que o servidor usa ('nome_corretora', 'senha'...), ou null.
export const erroDoContratado = (t, erro) => {
  const generico = t('AGENTS.CONTRATADOS.ERRO.GENERICO');
  const resposta = erro?.response;
  if (resposta?.status !== STATUS_RECUSA) {
    return { campo: null, texto: generico, code: null };
  }
  const { code = null, campo = null, error = '' } = resposta.data || {};
  const doCodigo = TEXTO_DO_CODIGO[code];
  const texto = doCodigo ? doCodigo(t) : error || generico;
  return { campo, texto, code };
};

// #3273 — as opções da comissão da corretora (ChoiceSelect, nunca <select>): um ponto percentual inteiro por opção, da
// mínima à máxima da faixa, com o rótulo do i18n do modelo ("10%"). A mínima leva a dica `dicaDaMenor` e a máxima a
// `dicaDaMaior` (a comissão entra no preço: a menor é o seguro mais barato para o cliente, a maior o mais caro).
export const opcoesDaComissao = (
  t,
  { rotulo, dicaDaMenor, dicaDaMaior },
  { minima, maxima }
) =>
  Array.from({ length: maxima - minima + 1 }, (_, indice) => {
    const percentual = minima + indice;
    const opcao = { value: percentual, label: t(rotulo, { percentual }) };
    if (percentual === minima) return { ...opcao, hint: t(dicaDaMenor) };
    if (percentual === maxima) return { ...opcao, hint: t(dicaDaMaior) };
    return opcao;
  });

// #3273 — o CNPJ como o servidor o guarda: só letras maiúsculas e dígitos, sem pontos, barra e traço (desde julho de
// 2026 a Receita emite CNPJ com letras). Sem regex: um caractere por vez.
const LETRA_OU_DIGITO = caractere =>
  (caractere >= '0' && caractere <= '9') ||
  (caractere >= 'A' && caractere <= 'Z');
export const caracteresDoCnpj = valor =>
  [...valor.toUpperCase()].filter(LETRA_OU_DIGITO).join('');
