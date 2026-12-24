// #2899 (E6.5) — guardar o seguro que a pessoa tem em outra corretora: escolher
// o PDF (um que já chegou na conversa ou um do computador), ler, conferir o que
// foi lido e responder se a pessoa quer o lembrete, que já guarda. Fala com a
// fonte e guarda o estado; a gaveta só desenha. Molde: carteira/useAnexarPdf.js.
//
// O que o PDF não trouxe fica vazio ("não achei" nunca vira dado) e a tela pede
// para a pessoa escrever. O valor achado sem certeza (`confira`) só é guardado
// se a pessoa disser que está certo. Arquivo grande demais nem é enviado. A
// resposta de uma leitura antiga nunca preenche a tela de outra (`rodada`).
//
// #4126 — a leitura demora: fechar a gaveta no meio não a perde (`dona`: só para
// a mesma pessoa). Guardar que cai na rede tenta de novo sozinho, uma vez; o
// servidor não cria dois. Se ainda assim não der, o que a pessoa conferiu fica.
import { computed, ref } from 'vue';
import { doCampoDeData, paraCampoDeData } from './formatosDoSeguro';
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
  LIDO: 'lido',
};

const NAO_LEU = 'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_LEU';
const NAO_GUARDOU = 'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_GUARDOU';
const NAO_E_APOLICE = 'nao_e_apolice';
const LEITURA_EXPIROU = 'leitura_expirou';
const REPETIDO = 'seguro_de_fora_repetido';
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
  [REPETIDO]: 'RELACIONAMENTOS_CARTEIRA.DE_FORA.REPETIDO',
};
const fraseDaRecusa = (codigo, padrao) =>
  FRASES_DE_FORA[codigo] || chaveDaRecusa(codigo, padrao);
const FORMULARIO_VAZIO = {
  tipo: '',
  seguradora: '',
  termina: '',
  corretora: '',
};
const OBRIGATORIOS = ['tipo', 'seguradora', 'termina'];
const SEM_FALTA = {
  tipo: false,
  seguradora: false,
  termina: false,
};

export const useSeguroDeFora = ({ fonte, pessoaId }) => {
  const cabe = useLimiteDoPdf();
  const passo = ref(PASSOS_DE_FORA.ABRINDO);
  const arquivos = ref([]);
  // A chave do catálogo da frase de erro; vazia quando não há erro.
  const erro = ref('');
  const leituraId = ref(null);
  const formulario = ref({ ...FORMULARIO_VAZIO });
  // Os campos que a leitura não achou: a tela diz "Não achei" embaixo deles.
  const naoAchou = ref([]);
  const tambem = ref([]);
  const confirmados = ref([]);
  const falta = ref({ ...SEM_FALTA });
  // Os campos lidos abertos para a pessoa corrigir.
  const corrigindo = ref(false);
  // A resposta do lembrete que está sendo guardada; null quando nenhuma.
  const guardando = ref(null);
  // A última leitura pedida, para "Tentar de novo" quando ela falha.
  const ultimaOrigem = ref(null);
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
    confirmados.value = [];
  };

  const abrir = async () => {
    const emAndamento = [PASSOS_DE_FORA.LENDO, PASSOS_DE_FORA.LIDO];
    if (dona === pessoaId() && emAndamento.includes(passo.value)) {
      erro.value = '';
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

  const receber = ({ leituraId: id, lido, tambem: resto }) => {
    leituraId.value = id;
    formulario.value = {
      tipo: lido.tipo ?? '',
      seguradora: lido.seguradora ?? '',
      termina: lido.termina ? paraCampoDeData(lido.termina) : '',
      corretora: lido.corretora ?? '',
    };
    naoAchou.value = Object.keys(FORMULARIO_VAZIO).filter(
      campo => !formulario.value[campo]
    );
    tambem.value = resto;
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
      erro.value = fraseDaRecusa(codigo, NAO_LEU);
      // O que não é apólice, ou é grande demais, não muda lendo de novo: só outro arquivo.
      if ([NAO_E_APOLICE, ARQUIVO_GRANDE].includes(codigo))
        ultimaOrigem.value = null;
      voltarAEscolher();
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
    if (campo in falta.value) falta.value = { ...falta.value, [campo]: false };
  };

  const trocarConfirmado = campo => {
    confirmados.value = confirmados.value.includes(campo)
      ? confirmados.value.filter(nome => nome !== campo)
      : [...confirmados.value, campo];
  };

  const mandar = async dados => {
    try {
      return await fonte.guardarDeFora(dona, dados);
    } catch (falha) {
      if (RESPONDEU.includes(falha?.name)) throw falha;
      await esperar();
      return fonte.guardarDeFora(dona, dados);
    }
  };

  const naoGuardou = falha => {
    const codigo = codigoDaRecusa(falha);
    erro.value = fraseDaRecusa(codigo, NAO_GUARDOU);
    if (codigo === TEXTO_LONGO) corrigindo.value = true;
    // Já está na ficha: reabrir a gaveta começa outro.
    if (codigo === REPETIDO) dona = null;
    if (codigo === LEITURA_EXPIROU) voltarAEscolher();
  };

  // `querLembrete`: a resposta, true ou false. Devolve o seguro guardado; `null`
  // quando falta algo (a tela diz o quê) ou quando não deu para guardar (a frase
  // fica em `erro`).
  const guardar = async querLembrete => {
    if (guardando.value !== null) return null;
    const termina = doCampoDeData(formulario.value.termina);
    falta.value = {
      ...Object.fromEntries(
        OBRIGATORIOS.map(campo => [campo, !formulario.value[campo].trim()])
      ),
      termina: termina === null,
    };
    erro.value = '';
    if (Object.values(falta.value).some(Boolean)) return null;
    guardando.value = querLembrete;
    const minha = rodada;
    try {
      const guardado = await mandar({
        leituraId: leituraId.value,
        querLembrete,
        campos: { ...formulario.value, termina },
        confirmados: confirmados.value,
      });
      if (minha !== rodada) return null;
      dona = null;
      return guardado;
    } catch (falha) {
      if (minha === rodada) naoGuardou(falha);
      return null;
    } finally {
      guardando.value = null;
    }
  };

  return {
    passo,
    arquivos,
    erro,
    formulario,
    naoAchou,
    tambem,
    confirmados,
    corrigindo,
    falta,
    guardando,
    podeTentarDeNovo: computed(() => Boolean(erro.value && ultimaOrigem.value)),
    abrir,
    ler,
    tentarDeNovo,
    outroArquivo,
    mudar,
    trocarConfirmado,
    guardar,
  };
};
