// #2899 (E6.5) — guardar o seguro que a pessoa tem em outra corretora: escolher
// o PDF (um que já chegou na conversa ou um do computador), ler, conferir o que
// foi lido e responder se a pessoa quer o lembrete, que já guarda. Fala com a
// fonte e guarda o estado; a gaveta só desenha. Molde: carteira/useAnexarPdf.js.
//
// O que o PDF não trouxe fica vazio ("não achei" nunca vira dado) e a tela pede
// para a pessoa escrever. O valor achado sem certeza (`valorIncerto`) só é
// guardado se a pessoa disser que está certo. Arquivo grande demais nem é
// enviado. A resposta de uma leitura antiga nunca preenche a tela de outra
// (`rodada`).
//
// #4126 — a leitura demora: fechar a gaveta no meio não a perde (`dona`: só para
// a mesma pessoa). Guardar que cai na rede tenta de novo sozinho, uma vez; o
// servidor não cria dois. Se ainda assim não der, o que a pessoa conferiu fica.
// A leitura que saiu do servidor é refeita por dentro, com a mesma resposta. O
// que está na tela é o que vai: todos os campos seguem, inclusive os vazios.
//
// #4222 — o PDF que a leitura disse que não é uma apólice para em DUVIDA: a
// pessoa diz que é (`dizerQueE`) e escreve os dados, ou escolhe outro.
import { computed, ref } from 'vue';
import {
  doCampoDeData,
  paraCampoDeData,
  valorDigitado,
} from './formatosDoSeguro';
import { NAO_ACHEI, SEM_ACESSO } from '../ficha/falhas';
import {
  ARQUIVO_GRANDE,
  RECUSADO,
  chaveDaRecusa,
  codigoDaRecusa,
} from './recusas';
import { useLimiteDoPdf } from './useLimiteDoPdf';

export const PASSOS_DE_FORA = {
  ABRINDO: 'abrindo',
  ERRO: 'erro',
  ARQUIVO: 'arquivo',
  LENDO: 'lendo',
  DUVIDA: 'duvida',
  LIDO: 'lido',
};

const NAO_LEU = 'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_LEU';
const NAO_GUARDOU = 'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_GUARDOU';
const NAO_E_APOLICE = 'nao_e_apolice';
const LEITURA_EXPIROU = 'leitura_expirou';
const TEXTO_LONGO = 'texto_longo';
// O servidor respondeu que não: pedir igual de novo não muda a resposta.
const RESPONDEU = [RECUSADO, NAO_ACHEI, SEM_ACESSO];
const ESPERA_MS = 1500;
const esperar = () =>
  new Promise(resolve => {
    setTimeout(resolve, ESPERA_MS);
  });
// Recusas cuja frase de sempre não serve aqui: ela fala de "guardar sem ler"
// (que não existe para o seguro de fora), do motivo da renovação ou de pedir o
// PDF à seguradora, que não atende esta corretora: quem tem a apólice é o cliente.
const FRASES_DE_FORA = {
  [ARQUIVO_GRANDE]: 'RELACIONAMENTOS_CARTEIRA.DE_FORA.ARQUIVO_GRANDE',
  nao_deu_para_ler: 'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_DEU_PARA_LER',
  leitura_desligada: 'RELACIONAMENTOS_CARTEIRA.DE_FORA.DESLIGADA',
  [TEXTO_LONGO]: 'RELACIONAMENTOS_CARTEIRA.DE_FORA.TEXTO_LONGO',
};
const fraseDaRecusa = (codigo, padrao) =>
  FRASES_DE_FORA[codigo] || chaveDaRecusa(codigo, padrao);
const FORMULARIO_VAZIO = {
  tipo: '',
  seguradora: '',
  termina: '',
  corretora: '',
  numero: '',
  comeca: '',
  valor: '',
  bem: '',
};
const OBRIGATORIOS = ['tipo', 'seguradora', 'termina'];
const SEM_FALTA = {
  tipo: false,
  seguradora: false,
  termina: false,
  comeca: false,
  valor: false,
};
// O tamanho que o servidor guarda.
export const TEXTO_MAXIMO = 255;
// "2.250,90": como no resumo, e como `valorDigitado` lê (vírgula é o decimal).
const valorParaCampo = valor =>
  Number.isFinite(valor)
    ? new Intl.NumberFormat('pt-BR', { minimumFractionDigits: 2 }).format(valor)
    : '';
const PARA_CAMPO = {
  termina: paraCampoDeData,
  comeca: paraCampoDeData,
  valor: valorParaCampo,
};
const doLido = (campo, valor) =>
  campo in PARA_CAMPO
    ? PARA_CAMPO[campo](valor)
    : String(valor ?? '').slice(0, TEXTO_MAXIMO);

export const useSeguroDeFora = ({ fonte, pessoaId }) => {
  const cabe = useLimiteDoPdf();
  const passo = ref(PASSOS_DE_FORA.ABRINDO);
  const arquivos = ref([]);
  // A chave do catálogo da frase de erro; vazia quando não há erro.
  const erro = ref('');
  const leituraId = ref(null);
  const formulario = ref({ ...FORMULARIO_VAZIO });
  // Os campos obrigatórios que a leitura não achou: abrem para a pessoa escrever.
  const naoAchou = ref([]);
  // O valor achado sem "R$", e se a pessoa disse que está certo.
  const valorIncerto = ref(false);
  const valorCerto = ref(false);
  const falta = ref({ ...SEM_FALTA });
  // Os campos lidos abertos para a pessoa corrigir.
  const corrigindo = ref(false);
  // A resposta do lembrete que está sendo guardada; null quando nenhuma.
  const guardando = ref(null);
  // A última leitura pedida, para "Tentar de novo" quando ela falha.
  const ultimaOrigem = ref(null);
  // A leitura saiu do servidor e está sendo refeita, para guardar.
  const relendo = ref(false);
  // A leitura saiu e não deu para refazer: só resta pedir para ler de novo.
  const precisaLer = ref(false);
  const ultimaResposta = ref(null);
  // A leitura disse que não é uma apólice, e a pessoa disse que é.
  const dito = ref(false);
  // De quem é a leitura que está na tela.
  let dona = null;
  let rodada = 0;
  let abertura = 0;
  let listaCaiu = false;

  const zerar = () => {
    rodada += 1;
    erro.value = '';
    corrigindo.value = false;
    falta.value = { ...SEM_FALTA };
    valorCerto.value = false;
    guardando.value = null;
    relendo.value = false;
    precisaLer.value = false;
    dito.value = false;
  };

  const abrir = async () => {
    const emAndamento = [
      PASSOS_DE_FORA.LENDO,
      PASSOS_DE_FORA.DUVIDA,
      PASSOS_DE_FORA.LIDO,
    ];
    if (dona === pessoaId() && emAndamento.includes(passo.value)) {
      erro.value = '';
      precisaLer.value = false;
      return;
    }
    zerar();
    dona = null;
    abertura += 1;
    listaCaiu = false;
    ultimaOrigem.value = null;
    arquivos.value = [];
    const minha = rodada;
    passo.value = PASSOS_DE_FORA.ABRINDO;
    try {
      const lista = await fonte.arquivosDeFora(pessoaId());
      if (minha !== rodada) return;
      arquivos.value = lista;
      passo.value = PASSOS_DE_FORA.ARQUIVO;
    } catch {
      if (minha !== rodada) return;
      listaCaiu = true;
      passo.value = PASSOS_DE_FORA.ERRO;
    }
  };

  // De volta à escolha. Se a lista da conversa não tinha aberto, busca de novo por dentro: ela aparece quando chegar.
  const voltarAEscolher = async () => {
    passo.value = PASSOS_DE_FORA.ARQUIVO;
    if (!listaCaiu) return;
    listaCaiu = false;
    const minha = abertura;
    try {
      const lista = await fonte.arquivosDeFora(pessoaId());
      if (minha === abertura) arquivos.value = lista;
    } catch {
      if (minha === abertura) listaCaiu = true;
    }
  };

  const receber = ({ leituraId: id, lido, tambem }) => {
    leituraId.value = id;
    const tudo = {
      ...lido,
      ...Object.fromEntries(tambem.map(({ campo, valor }) => [campo, valor])),
    };
    formulario.value = Object.fromEntries(
      Object.keys(FORMULARIO_VAZIO).map(campo => [
        campo,
        doLido(campo, tudo[campo]),
      ])
    );
    naoAchou.value = OBRIGATORIOS.filter(campo => !formulario.value[campo]);
    valorIncerto.value = tambem.some(
      ({ campo, confira }) => campo === 'valor' && confira
    );
    passo.value = PASSOS_DE_FORA.LIDO;
  };

  // `origem`: `{ arquivo }` (o File do computador) ou `{ anexoId }`.
  const ler = async origem => {
    if (origem.arquivo && !cabe(origem.arquivo)) {
      erro.value = fraseDaRecusa(ARQUIVO_GRANDE, NAO_LEU);
      // "Tentar de novo" releria o PDF anterior, não este.
      ultimaOrigem.value = null;
      voltarAEscolher();
      return;
    }
    zerar();
    const minha = rodada;
    ultimaOrigem.value = origem;
    dona = pessoaId();
    passo.value = PASSOS_DE_FORA.LENDO;
    try {
      const lida = await fonte.lerDeFora(pessoaId(), origem);
      if (minha === rodada) receber(lida);
    } catch (falha) {
      if (minha !== rodada) return;
      const codigo = codigoDaRecusa(falha);
      if (codigo === NAO_E_APOLICE) {
        leituraId.value = falha.leituraId;
        passo.value = PASSOS_DE_FORA.DUVIDA;
        return;
      }
      erro.value = fraseDaRecusa(codigo, NAO_LEU);
      // O que é grande demais não muda lendo de novo: só outro arquivo.
      if (codigo === ARQUIVO_GRANDE) ultimaOrigem.value = null;
      voltarAEscolher();
    }
  };

  // "É a apólice": nada foi lido, e a pessoa escreve o que o seguro precisa.
  const dizerQueE = () => {
    receber({ leituraId: leituraId.value, lido: {}, tambem: [] });
    dito.value = true;
  };

  // O PDF escolhido, para "Ver PDF": `arquivo` do computador ou `url` do que
  // está na conversa.
  const escolhido = computed(() => {
    const { arquivo, anexoId } = ultimaOrigem.value || {};
    const daConversa = arquivos.value.find(({ id }) => id === anexoId);
    return { arquivo: arquivo ?? null, url: daConversa?.url ?? '' };
  });

  // Do PDF que a pessoa disse que é a apólice, a releitura só precisa existir.
  const lerOuSerDito = async pessoa => {
    try {
      return await fonte.lerDeFora(pessoa, ultimaOrigem.value);
    } catch (falha) {
      if (dito.value && codigoDaRecusa(falha) === NAO_E_APOLICE) return falha;
      throw falha;
    }
  };

  // A leitura saiu do servidor: lê o mesmo PDF de novo e fica com o que está na
  // tela. Devolve a leitura nova, ou null quando a tela já é de outra.
  const reler = async pessoa => {
    const minha = rodada;
    relendo.value = true;
    try {
      const lida = await lerOuSerDito(pessoa);
      if (minha !== rodada) return null;
      leituraId.value = lida.leituraId;
      precisaLer.value = false;
      return lida.leituraId;
    } catch (falha) {
      if (minha === rodada) precisaLer.value = true;
      throw falha;
    } finally {
      if (minha === rodada) relendo.value = false;
    }
  };

  const tentarDeNovo = () => {
    if (ultimaOrigem.value) ler(ultimaOrigem.value);
  };

  const outroArquivo = () => {
    zerar();
    ultimaOrigem.value = null;
    voltarAEscolher();
  };

  const mudar = (campo, valor) => {
    formulario.value = { ...formulario.value, [campo]: valor };
    // O valor que a pessoa escreveu não tem dúvida.
    if (campo === 'valor') valorIncerto.value = false;
    if (campo in falta.value) falta.value = { ...falta.value, [campo]: false };
  };

  const trocarValorCerto = () => {
    valorCerto.value = !valorCerto.value;
  };

  // O começo que cai depois do fim não é guardado, e a tela não o mostra.
  const comecaCabe = computed(() => {
    const { comeca, termina } = formulario.value;
    return !comeca || !termina || comeca <= termina;
  });

  // Marca o que falta ou não serve, e diz se está tudo certo.
  const conferir = () => {
    const { valor, termina } = formulario.value;
    falta.value = {
      ...Object.fromEntries(
        OBRIGATORIOS.map(campo => [campo, !formulario.value[campo].trim()])
      ),
      termina: doCampoDeData(termina) === null,
      comeca: corrigindo.value && !comecaCabe.value,
      valor: Boolean(valor.trim()) && valorDigitado(valor) === null,
    };
    return !Object.values(falta.value).some(Boolean);
  };

  // O fim da correção: com tudo certo, volta ao resumo. Devolve se voltou.
  const terminarCorrecao = () => {
    if (!conferir()) return false;
    corrigindo.value = false;
    naoAchou.value = [];
    return true;
  };

  const camposParaGuardar = () => {
    const { termina, comeca, valor, ...textos } = formulario.value;
    const valorVale = !valorIncerto.value || valorCerto.value;
    return {
      ...textos,
      termina: doCampoDeData(termina),
      comeca: comecaCabe.value ? doCampoDeData(comeca) : null,
      valor: valorVale ? valorDigitado(valor) : null,
    };
  };

  const mandar = async (pessoa, dados) => {
    try {
      return await fonte.guardarDeFora(pessoa, dados);
    } catch (falha) {
      if (RESPONDEU.includes(falha?.name)) throw falha;
      await esperar();
      return fonte.guardarDeFora(pessoa, dados);
    }
  };

  // A pessoa e os dados são os do toque: o que mudar na tela depois não entra.
  const mandarOuReler = async querLembrete => {
    const pessoa = dona;
    const dados = {
      leituraId: leituraId.value,
      querLembrete,
      campos: camposParaGuardar(),
      ...(dito.value && { eApolice: true }),
    };
    const minha = rodada;
    try {
      return await mandar(pessoa, dados);
    } catch (falha) {
      if (codigoDaRecusa(falha) !== LEITURA_EXPIROU) throw falha;
      if (minha !== rodada) return null;
      const nova = await reler(pessoa);
      return nova && mandar(pessoa, { ...dados, leituraId: nova });
    }
  };

  // `querLembrete`: a resposta, true ou false. Devolve o seguro guardado; `null`
  // quando falta algo (a tela diz o quê) ou quando não deu para guardar (a frase
  // fica em `erro`).
  const guardar = async querLembrete => {
    if (guardando.value !== null) return null;
    erro.value = '';
    if (!conferir()) return null;
    guardando.value = querLembrete;
    ultimaResposta.value = querLembrete;
    const minha = rodada;
    try {
      const guardado = await mandarOuReler(querLembrete);
      if (minha !== rodada) return null;
      dona = null;
      return guardado;
    } catch (falha) {
      if (minha === rodada)
        erro.value = precisaLer.value
          ? ''
          : fraseDaRecusa(codigoDaRecusa(falha), NAO_GUARDOU);
      return null;
    } finally {
      if (minha === rodada) guardando.value = null;
    }
  };

  // "Ler de novo": lê o mesmo PDF e guarda com a resposta que já foi dada.
  const lerEGuardar = () => guardar(ultimaResposta.value);

  return {
    passo,
    arquivos,
    erro,
    formulario,
    naoAchou,
    valorIncerto,
    valorCerto,
    comecaCabe,
    corrigindo,
    falta,
    guardando,
    relendo,
    precisaLer,
    ultimaResposta,
    dito,
    escolhido,
    dizerQueE,
    podeTentarDeNovo: computed(() => Boolean(erro.value && ultimaOrigem.value)),
    abrir,
    ler,
    tentarDeNovo,
    outroArquivo,
    mudar,
    trocarValorCerto,
    terminarCorrecao,
    guardar,
    lerEGuardar,
  };
};
