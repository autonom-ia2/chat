// #2897 — a carteira de seguros lida do servidor
// (dashboard/api/relacionamentosSeguros.js), no formato que as peças da tela
// usam. Duas traduções moram aqui, e só aqui:
//
//   1. datas. O servidor fala `comeca`, `termina` e `nascimento` (#3043) como
//      "AAAA-MM-DD" (data sem hora, na leitura e na escrita). As peças guardam
//      a data em segundos, ao meio-dia do relógio de quem lê: formatada, ela
//      cai sempre no mesmo dia.
//      A ida e a volta usam o mesmo relógio (carteira/formatosDoSeguro.js), e
//      nenhuma passa por UTC. `selo` e `dias` vêm prontos, no dia da conta, e
//      seguem como vieram. O que é instante (quando chegou, quando foi
//      cancelado, cada passo da história) já vem em segundos;
//   2. recusas. 404 é `NAO_ACHEI` (o seguro não existe mais, é de outra conta ou
//      a conta não tem a carteira); 401 e 403 são `SEM_ACESSO` (quem olha não
//      pode ver ou editar a pessoa); 422 é `RECUSADO`, com o código que o
//      servidor mandou em `codigo` (carteira/recusas.js). 413 também é
//      `RECUSADO`, com o código `arquivo_grande`: o arquivo passou do limite do
//      servidor web e nem chegou à carteira, que responderia a mesma coisa. O
//      resto sobe como veio.
//
// O link do PDF vale um minuto: `pdf(id)` pede um novo a cada chamada e nada
// aqui o guarda.
import SegurosAPI from 'dashboard/api/relacionamentosSeguros';
import { doCampoDeData, paraCampoDeData } from '../carteira/formatosDoSeguro';
import { ARQUIVO_GRANDE, RECUSADO } from '../carteira/recusas';
import { NAO_ACHEI, SEM_ACESSO } from '../ficha/falhas';
import { preenchido } from '../lista/filtros';

// ---- datas -----------------------------------------------------------------

const CAMPOS_DE_DATA = ['comeca', 'termina', 'nascimento'];
const ehData = campo => CAMPOS_DE_DATA.includes(campo);

// #3043 — o nascimento do segurado só quando o servidor o manda.
const nascimentoDaTela = seguro =>
  'nascimento' in seguro
    ? { nascimento: doCampoDeData(seguro.nascimento) }
    : {};

const mudancaDoPdf = mudanca =>
  ehData(mudanca.campo)
    ? {
        ...mudanca,
        antes: doCampoDeData(mudanca.antes),
        noPdf: doCampoDeData(mudanca.noPdf),
      }
    : mudanca;

// #4066 — o que o PDF diz de diferente do cadastro. Nulo quando não há o que
// conferir e para quem só pode ver.
const paraConferirDaTela = aviso =>
  aviso && { ...aviso, mudancas: aviso.mudancas.map(mudancaDoPdf) };

// #4146 — as parcelas da apólice, só no seguro aberto na gaveta.
const parcelaDaTela = parcela =>
  parcela && { ...parcela, vence: doCampoDeData(parcela.vence) };
const pagamentoDaTela = ({ pagamento }) =>
  pagamento
    ? {
        pagamento: {
          ...pagamento,
          parcelas: pagamento.parcelas.map(parcelaDaTela),
          proxima: parcelaDaTela(pagamento.proxima),
        },
      }
    : {};

const seguroDaTela = seguro => ({
  ...seguro,
  comeca: doCampoDeData(seguro.comeca),
  termina: doCampoDeData(seguro.termina),
  ...nascimentoDaTela(seguro),
  pdfParaConferir: paraConferirDaTela(seguro.pdfParaConferir),
  ...pagamentoDaTela(seguro),
});

// #3043 — do nascimento, a história guarda só que mudou (sem antes nem
// depois): segue como veio.
const mudancaDaTela = mudanca =>
  ehData(mudanca.campo) && 'depois' in mudanca
    ? {
        ...mudanca,
        antes: doCampoDeData(mudanca.antes),
        depois: doCampoDeData(mudanca.depois),
      }
    : mudanca;

const passoDaTela = passo => ({
  ...passo,
  mudancas: passo.mudancas?.map(mudancaDaTela) ?? null,
});

// O que a tela corrigiu, como o servidor lê: a data volta a ser "AAAA-MM-DD".
// Data apagada (`null`) segue `null`, que é como o servidor apaga o campo.
const correcaoDoServidor = dados =>
  Object.fromEntries(
    Object.entries(dados).map(([campo, valor]) => [
      campo,
      ehData(campo) && valor !== null ? paraCampoDeData(valor) : valor,
    ])
  );

// ---- recusas ---------------------------------------------------------------

const STATUS_RECUSADO = 422;
const STATUS_GRANDE_DEMAIS = 413;
const NOME_DO_STATUS = new Map([
  [404, NAO_ACHEI],
  [401, SEM_ACESSO],
  [403, SEM_ACESSO],
  [STATUS_RECUSADO, RECUSADO],
  [STATUS_GRANDE_DEMAIS, RECUSADO],
]);

const codigoDe = resposta => {
  if (resposta.status === STATUS_GRANDE_DEMAIS) return ARQUIVO_GRANDE;
  return resposta.status === STATUS_RECUSADO &&
    typeof resposta.data?.error === 'string'
    ? resposta.data.error
    : '';
};

const comNome = falha => {
  const resposta = falha?.response;
  const nome = NOME_DO_STATUS.get(resposta?.status);
  return nome
    ? Object.assign(new Error(falha.message, { cause: falha }), {
        name: nome,
        codigo: codigoDe(resposta),
      })
    : falha;
};

// `pedido()` é uma ida ao servidor: devolve o corpo da resposta. A fonte das
// renovações (fonte/renovacoesFonteReal.js) fala com o servidor por aqui: as
// recusas dela ganham os mesmos nomes.
export const noServidor = async pedido => {
  try {
    return (await pedido()).data;
  } catch (falha) {
    throw comNome(falha);
  }
};

const umSeguro = pedido => noServidor(pedido).then(seguroDaTela);
const variosSeguros = async pedido =>
  (await noServidor(pedido)).map(seguroDaTela);

// ---- o pedido da lista -----------------------------------------------------

// O que vai na URL: só o que está preenchido. "Quem cuida" (#2898) vai pelo id
// da pessoa.
const paramsDoPedido = ({ grupo, busca, ordem, pagina, filtros = {} }) =>
  Object.fromEntries(
    [
      ['grupo', grupo],
      ['busca', busca],
      ['ordem', ordem],
      ['pagina', pagina],
      ['filtros[tipo]', filtros.tipo],
      ['filtros[seguradora]', filtros.seguradora],
      ['filtros[cuida]', filtros.cuida],
    ].filter(([, valor]) => preenchido(valor))
  );

// #2899 (E6.2) — a leitura do PDF anexado roda em segundo plano: a fonte
// pergunta de PERGUNTA_MS em PERGUNTA_MS até sair de "lendo", por no máximo
// TENTATIVAS vezes. O PDF que não é apólice e o que não deu para ler chegam
// como a falha `RECUSADO` com o código (`nao_e_apolice`, `nao_deu_para_ler`) e a
// leitura (`leituraId`), com que a pessoa pode dizer que é a apólice.
const PERGUNTA_MS = 2000;
// O bastante para o PDF que é lido duas vezes (#4222).
const TENTATIVAS = 240;
const LENDO = 'lendo';

const esperarUmPouco = () =>
  new Promise(resolve => {
    setTimeout(resolve, PERGUNTA_MS);
  });

const recusaDaLeitura = (codigo, leituraId) =>
  Object.assign(new Error('A leitura do PDF não deu.'), {
    name: RECUSADO,
    codigo,
    leituraId,
  });

// Pergunta pela leitura até ela sair de "lendo" e devolve a resposta final.
const esperarALeitura = async perguntar => {
  for (let vez = 0; vez < TENTATIVAS; vez += 1) {
    // eslint-disable-next-line no-await-in-loop
    await esperarUmPouco();
    // eslint-disable-next-line no-await-in-loop
    const leitura = await noServidor(perguntar);
    if (leitura.recusa)
      throw recusaDaLeitura(leitura.recusa, leitura.leituraId);
    if (leitura.estado !== LENDO) return leitura;
  }
  throw recusaDaLeitura('nao_deu_para_ler');
};

const lerPdf = async (id, arquivo) => {
  const { leituraId } = await noServidor(() => SegurosAPI.lerPdf(id, arquivo));
  const leitura = await esperarALeitura(() =>
    SegurosAPI.leituraDoPdf(id, leituraId)
  );
  return {
    leituraId,
    outraApolice: Boolean(leitura.outraApolice),
    // #4066 — o PDF não é deste seguro: nada dele se compara, e a gaveta mostra
    // o aviso.
    ficaParaConferir: Boolean(leitura.ficaParaConferir),
    mudancas: (leitura.mudancas || []).map(mudancaDoPdf),
  };
};

// #2899 (E6.5) — o seguro de outra corretora. `origem` é `{ arquivo }` (o PDF
// escolhido no computador) ou `{ anexoId }` (um PDF da conversa). Devolve
// `{ leituraId, lido: { tipo, seguradora, termina, corretora }, tambem }`,
// com `termina` em segundos (nulo: não achei) e as datas de `tambem` também.
const doTambem = item =>
  ehData(item.campo) ? { ...item, valor: doCampoDeData(item.valor) } : item;

const lerDeFora = async (pessoaId, origem) => {
  const { leituraId } = await noServidor(() =>
    SegurosAPI.lerDeFora(pessoaId, origem)
  );
  const leitura = await esperarALeitura(() =>
    SegurosAPI.leituraDeFora(pessoaId, leituraId)
  );
  const lido = leitura.lido || {};
  return {
    leituraId,
    lido: { ...lido, termina: doCampoDeData(lido.termina) },
    tambem: (leitura.tambem || []).map(doTambem),
  };
};

// O que a tela conferiu, como o servidor lê: a data volta a ser "AAAA-MM-DD".
// `jaEstava` na resposta: o mesmo seguro já estava na ficha.
const guardarDeFora = (pessoaId, { campos, ...resto }) =>
  umSeguro(() =>
    SegurosAPI.guardarDeFora(pessoaId, {
      ...resto,
      campos: {
        ...campos,
        termina: paraCampoDeData(campos.termina),
        comeca: paraCampoDeData(campos.comeca),
      },
    })
  );

export const carteiraFonteReal = () => ({
  usaDemo: false,
  resumo: () => noServidor(() => SegurosAPI.resumo()),
  // `aba` vem de quem usa a lista (lista/useLista.js) e aqui não muda nada.
  contagens: (aba, { busca, filtros } = {}) =>
    noServidor(() => SegurosAPI.contagens(paramsDoPedido({ busca, filtros }))),
  async listar(pedido = {}) {
    const data = await noServidor(() =>
      SegurosAPI.lista(paramsDoPedido(pedido))
    );
    return {
      itens: data.itens.map(seguroDaTela),
      total: data.total,
      temMais: data.temMais,
    };
  },
  opcoesDeFiltro: () => noServidor(() => SegurosAPI.opcoesDeFiltro()),
  daPessoa: id => variosSeguros(() => SegurosAPI.daPessoa(id)),
  daEmpresa: id => variosSeguros(() => SegurosAPI.daEmpresa(id)),
  // A lista de pessoas: o selo de seguro de cada pessoa da página (`ids`). Vem
  // só quem tem seguro, com o selo e os dias prontos, no dia da conta.
  resumoPorPessoa: ids => noServidor(() => SegurosAPI.resumoPorPessoa(ids)),
  seguro: id => umSeguro(() => SegurosAPI.seguro(id)),
  historia: async id =>
    (await noServidor(() => SegurosAPI.historia(id))).map(passoDaTela),
  corrigir: (id, dados) =>
    umSeguro(() => SegurosAPI.corrigir(id, correcaoDoServidor(dados))),
  cancelar: id => umSeguro(() => SegurosAPI.cancelar(id)),
  voltarAAtivo: id => umSeguro(() => SegurosAPI.voltarAAtivo(id)),
  guardarPdf: (...pedido) => umSeguro(() => SegurosAPI.guardarPdf(...pedido)),
  tirarPdf: id => umSeguro(() => SegurosAPI.tirarPdf(id)),
  desfazerPdf: (id, guardado) =>
    umSeguro(() => SegurosAPI.desfazerPdf(id, guardado)),
  // #2899 (E6.2) — ler o PDF antes de guardar: `{ leituraId, outraApolice,
  // ficaParaConferir, mudancas }`, e guardar com os campos escolhidos (devolve o
  // seguro).
  lerPdf,
  guardarPdfLido: (id, leituraId, usar) =>
    umSeguro(() => SegurosAPI.guardarPdfLido(id, leituraId, usar)),
  // #4066 — o PDF diferente do cadastro, resolvido com um toque: `{ usar,
  // versao }`. Devolve o seguro como ficou; em `apolice_nova`, o seguro NOVO.
  conferirPdf: (id, dados) => umSeguro(() => SegurosAPI.conferirPdf(id, dados)),
  desfazerConferencia: (id, versao) =>
    umSeguro(() => SegurosAPI.desfazerConferencia(id, versao)),
  // #2898 — como a renovação terminou. As três devolvem o seguro como ficou.
  renovou: id => umSeguro(() => SegurosAPI.renovou(id)),
  naoRenovou: (id, dados) => umSeguro(() => SegurosAPI.naoRenovou(id, dados)),
  desfazerDesfecho: id => umSeguro(() => SegurosAPI.desfazerDesfecho(id)),
  // #2901 (E8) — "Enviar proposta" da cotação da renovação: devolve o seguro
  // como ficou (com a cotação de agora).
  enviarProposta: id => umSeguro(() => SegurosAPI.enviarProposta(id)),
  // A apólice nova do seguro `id`, escrita à mão: devolve o seguro NOVO.
  apoliceNova: (id, dados) =>
    umSeguro(() =>
      SegurosAPI.criar({ anteriorId: id, ...correcaoDoServidor(dados) })
    ),
  pdf: async id => (await noServidor(() => SegurosAPI.linkDoPdf(id))).url,
  // #2899 (E6.5) — o seguro de outra corretora: os PDFs das conversas da
  // pessoa, ler, guardar (devolve o seguro) e apagar.
  arquivosDeFora: pessoaId =>
    noServidor(() => SegurosAPI.arquivosDeFora(pessoaId)),
  lerDeFora,
  guardarDeFora,
  apagarDeFora: id => noServidor(() => SegurosAPI.apagar(id)),
  // #2899 (E6.6) — seu seguro em palavras simples: cada uma devolve
  // `{ texto, enviadoEm, vale, envio }`.
  palavras: id => noServidor(() => SegurosAPI.palavras(id)),
  escreverPalavras: id => noServidor(() => SegurosAPI.escreverPalavras(id)),
  salvarPalavras: (id, texto) =>
    noServidor(() => SegurosAPI.salvarPalavras(id, texto)),
  enviarPalavras: id => noServidor(() => SegurosAPI.enviarPalavras(id)),
});
