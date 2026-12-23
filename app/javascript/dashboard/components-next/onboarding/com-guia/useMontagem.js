import { computed, onBeforeUnmount, ref } from 'vue';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';

// O primeiro acesso com o Guia (#4087): descobre a empresa, monta a conta e
// ensaia o agente. A pessoa vê uma cena por vez, e o trabalho da próxima já
// está andando enquanto ela lê a atual.
//
// Cenas: abrindo → lendo → empresa → funil → loja → agente → montado. Com
// dúvida na empresa, `duvida` (escolher) ou `nada` (contar).
const ORDEM = ['empresa', 'funil', 'loja', 'agente', 'montado'];

// O ensaio que demora não segura a pessoa: a cena dele fica para quem quiser ver.
const ESPERA_DO_ENSAIO = 15 * 1000;

export const useMontagem = ({ aoDesistir }) => {
  const cena = ref('abrindo');
  const empresa = ref(null);
  const candidatas = ref([]);
  const montado = ref(null);
  const falas = ref([]);
  const revendo = ref(false);
  const pensando = ref(false);
  // O que foi dito por último, no lugar da fala da cena: { pessoa, guia }.
  const conversa = ref(null);

  const andaSozinha = computed(
    () => !revendo.value && ORDEM.slice(0, -1).includes(cena.value)
  );

  let montagem = null;
  let ensaio = null;
  // Cada empresa nova começa uma rodada: o que chegar da anterior não vale mais.
  let rodada = 0;
  let relogio = null;

  const ir = (proxima, { rever = false } = {}) => {
    conversa.value = null;
    revendo.value = rever;
    cena.value = proxima;
  };

  // Uma nova tentativa para o que caiu no caminho (rede, reinício do servidor).
  const pedir = (etapa, dados) =>
    PrimeirosPassosAPI.pedir(etapa, dados).catch(() =>
      PrimeirosPassosAPI.pedir(etapa, dados)
    );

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

  const ensaiar = minha => {
    ensaio = PrimeirosPassosAPI.pedir('ensaiar')
      .then(resultado => {
        if (minha === rodada) falas.value = resultado.falas;
      })
      .catch(() => {});
    return ensaio;
  };

  const montar = () => {
    rodada += 1;
    const minha = rodada;
    montado.value = null;
    falas.value = [];
    montagem = pedir('montar').then(resultado => {
      if (minha !== rodada) return;
      montado.value = resultado.montado;
      ensaiar(minha);
    });
    // Quem trata a falha é quem espera a montagem (seguir, falar).
    montagem.catch(() => {});
  };

  const receber = ({ situacao, achadas }) => {
    if (situacao === 'clara') {
      [empresa.value] = achadas;
      montar();
      ir('empresa');
      return;
    }
    candidatas.value = achadas;
    ir(situacao === 'duvida' ? 'duvida' : 'nada');
  };

  const descobrir = async dados => {
    ir('lendo');
    try {
      receber(await pedir('empresa', dados));
    } catch {
      ir('nada');
    }
  };

  const comecar = async () => {
    try {
      const { data } = await PrimeirosPassosAPI.get();
      empresa.value = data.empresa;
      montado.value = data.montado;
    } catch {
      // Sem saber onde parou, começa do começo.
    }
    if (montado.value) {
      ir('montado');
      ensaiar(rodada);
    } else if (empresa.value) {
      montar();
      ir('empresa');
    } else {
      descobrir();
    }
  };

  const naoEhMinha = () => {
    rodada += 1;
    candidatas.value = [];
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

  // O que ela escreveu ou falou. Responde onde ela está.
  const falar = async texto => {
    if (['nada', 'duvida'].includes(cena.value)) {
      descobrir({ conta: texto });
      return;
    }
    const minha = rodada;
    const mesmaEmpresa = () => minha === rodada;
    conversa.value = { pessoa: texto, guia: '' };
    pensando.value = true;
    try {
      await montagem;
      const resposta = await pedir('corrigir', { pedido: texto });
      if (!mesmaEmpresa()) return;
      if (resposta.outra_empresa) {
        naoEhMinha();
        return;
      }
      if (resposta.montado) montado.value = resposta.montado;
      if (resposta.mudou) ensaiar(minha);
      conversa.value = { pessoa: texto, guia: resposta.fala };
    } catch {
      if (mesmaEmpresa()) conversa.value = { pessoa: texto, guia: null };
    } finally {
      pensando.value = false;
    }
  };

  onBeforeUnmount(() => {
    rodada += 1;
    clearTimeout(relogio);
  });

  return {
    cena,
    empresa,
    candidatas,
    montado,
    falas,
    revendo,
    pensando,
    conversa,
    andaSozinha,
    comecar,
    seguir,
    falar,
    naoEhMinha,
    escolher: posicao => descobrir({ candidata: posicao }),
    rever: qual => ir(qual, { rever: true }),
  };
};
