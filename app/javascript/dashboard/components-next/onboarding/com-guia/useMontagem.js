import { computed, onBeforeUnmount, ref } from 'vue';
import PrimeirosPassosAPI, { foraDoAr } from 'dashboard/api/primeirosPassos';
import { pareceCnpj } from './pareceCnpj';

// O primeiro acesso com o Guia (#4087): descobre a empresa, monta a conta e
// ensaia o agente. A pessoa vê uma cena por vez, e o trabalho da próxima já
// está andando enquanto ela lê a atual.
//
// Cenas: abrindo → lendo → empresa → funil → loja → agente → montado →
// conectar. Com dúvida na empresa, `duvida` (escolher) ou `nada` (contar).
const ORDEM = ['empresa', 'funil', 'loja', 'agente', 'montado'];

// O ensaio que demora não segura a pessoa: a cena dele fica para quem quiser ver.
const ESPERA_DO_ENSAIO = 15 * 1000;

// O CNPJ que demora ou cai segue o caminho do que não abriu.
const ESPERA_DO_CNPJ = 8 * 1000;
const ESPERA_DO_AVISO = 3 * 1000;

// `ondeConectou`: (assíncrono) ela já tem um WhatsApp aqui, conectado ou não?
// `aoLevar`: na hora de conectar, o Guia entendeu para onde a tela vai.
export const useMontagem = ({
  aoDesistir,
  ondeConectou = async () => false,
  aoLevar = () => {},
}) => {
  const cena = ref('abrindo');
  const empresa = ref(null);
  const candidatas = ref([]);
  const caixaDoTeste = ref(null);
  const montado = ref(null);
  const falas = ref([]);
  const ensaiando = ref(false);
  const revendo = ref(false);
  const pensando = ref(false);
  // Ela já respondeu alguma coisa, ou voltou outro dia: o Guia não se apresenta.
  const respondeu = ref(false);
  const voltou = ref(false);
  // O que foi dito por último, no lugar da fala da cena: { pessoa, guia }.
  const conversa = ref(null);
  // O CNPJ ou o site que ela mandou e não abriu: { dito, qual, deNovo }.
  const naoAbriu = ref(null);

  const andaSozinha = computed(
    () => !revendo.value && ORDEM.slice(0, -1).includes(cena.value)
  );

  let montagem = null;
  let ensaio = null;
  // Cada empresa nova começa uma rodada: o que chegar da anterior não vale mais.
  let rodada = 0;
  let vezDoEnsaio = 0;
  let relogio = null;
  // Saiu da tela: ninguém mais espera o que ela pediu.
  const saida = new AbortController();

  const ir = (proxima, { rever = false } = {}) => {
    conversa.value = null;
    voltou.value = false;
    revendo.value = rever;
    cena.value = proxima;
  };

  // Uma nova tentativa para o trabalho que falhou no servidor. A rede que cai já
  // é tratada em `PrimeirosPassosAPI.pedir`, sem repetir o trabalho.
  const pedir = (etapa, dados, signal = saida.signal) =>
    PrimeirosPassosAPI.pedir(etapa, dados, signal).catch(erro => {
      const semResposta = erro.code === 'ai_request_timeout' || foraDoAr(erro);
      if (signal.aborted || semResposta) throw erro;
      return PrimeirosPassosAPI.pedir(etapa, dados, signal);
    });

  // Só entra a cena que tem o que mostrar: conta sem CRM não tem funil.
  const temOQueMostrar = {
    funil: () => Boolean(montado.value?.funil),
    loja: () =>
      Boolean(montado.value?.horario || montado.value?.etiquetas.length),
    agente: () => Boolean(montado.value?.agente && falas.value.length),
    montado: () => true,
  };
  const depoisDe = atual =>
    ORDEM.slice(ORDEM.indexOf(atual) + 1).find(nome => temOQueMostrar[nome]());

  // Vazio também é falha: a IA não respondeu nem a primeira pergunta.
  const buscarFalas = () =>
    PrimeirosPassosAPI.pedir('ensaiar', {}, saida.signal)
      .then(resultado => resultado.falas)
      .catch(() => []);

  // Vale o ensaio do agente como ele está agora: se este falhar, o de antes
  // também não serve.
  const ensaiar = () => {
    vezDoEnsaio += 1;
    const minha = rodada;
    const esta = vezDoEnsaio;
    const aindaVale = () => minha === rodada && esta === vezDoEnsaio;
    ensaiando.value = true;
    const fazer = async () => {
      let novas = await buscarFalas();
      if (!novas.length && aindaVale()) novas = await buscarFalas();
      if (!aindaVale()) return;
      ensaiando.value = false;
      const lendo = cena.value === 'agente' && falas.value.length > 0;
      falas.value = novas;
      if (novas.length || !lendo) return;
      // A conversa que ela lia não vale mais e não há outra: a cena acabou. A
      // resposta do Guia fica.
      revendo.value = false;
      cena.value = 'montado';
    };
    ensaio = fazer();
    return ensaio;
  };

  // `antes`: o que ainda falta confirmar no servidor para poder montar.
  const montar = (antes = () => true) => {
    rodada += 1;
    const minha = rodada;
    montado.value = null;
    falas.value = [];
    const fazer = async () => {
      if (!(await antes()) || minha !== rodada) return;
      const resultado = await pedir('montar');
      if (minha !== rodada) return;
      if (!resultado.montado) throw new Error('sem_montagem');
      montado.value = resultado.montado;
      ensaiar();
    };
    montagem = fazer();
    // Quem trata a falha é quem espera a montagem (seguir, falar).
    montagem.catch(() => {});
  };

  const perguntar = ({ situacao, achadas, nao_abriu: qual }, dito) => {
    rodada += 1;
    candidatas.value = achadas;
    naoAbriu.value = qual
      ? { dito, qual, deNovo: Boolean(naoAbriu.value) }
      : null;
    ir(situacao === 'duvida' ? 'duvida' : 'nada');
  };

  const receber = (resposta, dito) => {
    if (resposta.situacao !== 'clara') {
      perguntar(resposta, dito);
      return;
    }
    [empresa.value] = resposta.achadas;
    montar();
    ir('empresa');
  };

  let recusa = null;

  // O que o servidor ainda achar deste número não vale mais.
  const desistirDoCnpj = conta => {
    const aviso = new AbortController();
    // Sem rede, ele para: chegando depois, apagaria a resposta seguinte dela.
    const limite = setTimeout(() => aviso.abort(), ESPERA_DO_AVISO);
    recusa = PrimeirosPassosAPI.recusar(aviso.signal)
      .catch(() => {})
      .finally(() => clearTimeout(limite));
    perguntar({ situacao: 'nada', achadas: [], nao_abriu: 'cnpj' }, conta);
  };

  // Sem `dados`, é a primeira procura: não deu, ela conta. Se ela já contou e
  // o servidor não respondeu, perguntar de novo não leva a lugar nenhum.
  const descobrir = async dados => {
    if (saida.signal.aborted) return;
    rodada += 1;
    const minha = rodada;
    const cnpj = pareceCnpj(dados?.conta);
    const espera = new AbortController();
    const parar = () => espera.abort();
    saida.signal.addEventListener('abort', parar);
    const limite = cnpj ? setTimeout(parar, ESPERA_DO_CNPJ) : null;
    ir('lendo');
    try {
      const resposta = await pedir('empresa', dados, espera.signal);
      if (minha === rodada) receber(resposta, dados?.conta);
    } catch {
      if (minha !== rodada) return;
      if (cnpj) desistirDoCnpj(dados.conta);
      else if (dados) aoDesistir();
      else ir('nada');
    } finally {
      clearTimeout(limite);
      saida.signal.removeEventListener('abort', parar);
    }
  };

  // Ela tocou na empresa dela: a cena já é a dela, e a confirmação anda por trás.
  const escolher = posicao => {
    respondeu.value = true;
    empresa.value = candidatas.value[posicao];
    montar(async () => {
      const minha = rodada;
      const resposta = await pedir('empresa', { candidata: posicao });
      if (minha !== rodada) return false;
      if (resposta.situacao === 'clara') {
        [empresa.value] = resposta.achadas;
        return true;
      }
      perguntar(resposta);
      return false;
    });
    ir('empresa');
  };

  const comecar = async () => {
    const minha = rodada;
    try {
      const { data } = await PrimeirosPassosAPI.get();
      if (minha !== rodada) return;
      empresa.value = data.empresa;
      montado.value = data.montado;
      caixaDoTeste.value = data.caixa_do_teste ?? null;
    } catch {
      // Sem saber onde parou, o servidor devolve o que já existe.
      if (minha !== rodada) return;
    }
    if (montado.value) {
      const jaTemWhatsapp = await ondeConectou().catch(() => false);
      if (minha !== rodada) return;
      ir(jaTemWhatsapp ? 'conectar' : 'montado');
      voltou.value = true;
      ensaiar();
    } else if (empresa.value) {
      montar();
      ir('empresa');
    } else {
      descobrir();
    }
  };

  const naoEhMinha = () => {
    rodada += 1;
    respondeu.value = true;
    candidatas.value = [];
    naoAbriu.value = null;
    recusa = PrimeirosPassosAPI.recusar().catch(() => {});
    ir('nada');
  };

  const comPrazo = promessa =>
    Promise.race([
      promessa,
      new Promise(resolve => {
        relogio = setTimeout(resolve, ESPERA_DO_ENSAIO);
      }),
    ]);

  // Passa para a próxima cena, esperando o que ela mostra. `aindaVale`: quem
  // tocou na tela durante a espera quer ficar onde está.
  const seguir = async (aindaVale = () => true) => {
    const atual = cena.value;
    const minha = rodada;
    if (revendo.value) {
      ir('montado');
      return;
    }
    if (!andaSozinha.value) return;
    try {
      if (atual === 'empresa') await montagem;
      if (atual === 'loja' || depoisDe(atual) === 'montado')
        await comPrazo(ensaio);
    } catch {
      if (minha === rodada) aoDesistir();
      return;
    }
    // Enquanto esperava, ela pode ter ido para outro lugar.
    if (minha !== rodada || cena.value !== atual || !aindaVale()) return;
    ir(depoisDe(atual));
  };

  // O que ela escreveu ou falou. Responde onde ela está. `contexto`: o que ela
  // vê na hora de conectar.
  const falar = async (texto, contexto = {}) => {
    if (['nada', 'duvida'].includes(cena.value)) {
      respondeu.value = true;
      ir('lendo');
      await recusa;
      descobrir({ conta: texto });
      return;
    }
    const minha = rodada;
    const mesmaEmpresa = () => minha === rodada;
    conversa.value = { pessoa: texto, guia: '' };
    pensando.value = true;
    try {
      await montagem;
      // Sem segunda tentativa: o pedido repetido valeria em dobro.
      const resposta = await PrimeirosPassosAPI.pedir(
        cena.value === 'conectar' ? 'conectar' : 'corrigir',
        { pedido: texto, ...contexto },
        saida.signal
      );
      if (!mesmaEmpresa()) return;
      if (resposta.outra_empresa) {
        naoEhMinha();
        return;
      }
      if (resposta.montado) montado.value = resposta.montado;
      if (resposta.mudou) {
        // Ela está lendo a conversa do ensaio: fica até a nova chegar.
        if (cena.value !== 'agente') falas.value = [];
        ensaiar();
      }
      if (resposta.ir && cena.value === 'conectar') await aoLevar(resposta);
      conversa.value = { pessoa: texto, guia: resposta.fala };
    } catch {
      if (mesmaEmpresa()) conversa.value = { pessoa: texto, guia: null };
    } finally {
      pensando.value = false;
    }
  };

  // Toca de novo numa cena já montada. Sem ensaio para mostrar, faz um agora.
  const rever = qual => {
    ir(qual, { rever: true });
    if (qual === 'agente' && !falas.value.length && !ensaiando.value) ensaiar();
  };

  onBeforeUnmount(() => {
    rodada += 1;
    saida.abort();
    clearTimeout(relogio);
  });

  return {
    cena,
    empresa,
    candidatas,
    montado,
    caixaDoTeste,
    falas,
    ensaiando,
    revendo,
    pensando,
    conversa,
    naoAbriu,
    respondeu,
    voltou,
    andaSozinha,
    comecar,
    seguir,
    falar,
    naoEhMinha,
    escolher,
    rever,
    conectar: () => ir('conectar'),
    // A tela andou: vale o que o Guia diz dela, e não a última resposta.
    esquecerConversa: () => {
      if (!pensando.value) conversa.value = null;
    },
  };
};
