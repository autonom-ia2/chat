import { computed, getCurrentScope, onScopeDispose, ref } from 'vue';
import { useEventListener } from '@vueuse/core';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { comPrazo } from '../comPrazo';

// Vender na conversa (#4010), no post ou no anúncio que a tela de cuidar mostra. O estado vem do Painel (`sale`); aqui ficam o começo, a
// mudança e o fim da venda, e quem responde o Direct.
//
// O começo que falhou por nossa causa ou da Meta continua no servidor, sozinho: a pessoa pode sair, e quem voltar vê como está
// (`sale.request`). Quando nem isso deu, o servidor não soube, e quem tenta é a tela: sem internet, quando ela voltar; com internet, de
// tempos em tempos.
const RELER_MS = 15000;

export const useVendaNoPost = ({
  alvo,
  painel,
  vender,
  pararDeVender,
  falha,
  relerSemErro,
  caixa,
  aoComecar,
  aoFalhar,
  refazer,
}) => {
  const sale = computed(() => painel.value?.sale || null);
  const vende = computed(() => Boolean(sale.value?.selling_since));
  const disponivel = computed(() => Boolean(sale.value?.available));
  const atendente = computed(() => sale.value?.attendant || null);
  const quemEntra = computed(() => sale.value?.entry || null);
  const nome = computed(
    () => atendente.value?.name || quemEntra.value?.name || ''
  );
  const soRecebe = computed(() => Boolean(atendente.value?.only_welcomes));
  const mexeNosAgentes = usePermissionGranted('autonomia_manage');

  // '', 'indo', 'tentando' (o servidor continua sozinho), 'nao_deu' (ele parou de tentar), 'insistindo' (a tela continua, aberta), 'sem_internet'
  // ou 'mudou' (outra atendente entrou no meio).
  const estado = ref('');
  // Por que não começou: o código do servidor, com 'nao_deu'.
  const motivo = computed(() => sale.value?.request?.error || '');
  // Já vendia quando ela pediu: o que valeu foi a mudança do texto, e não o começo. Repetir o pedido não muda isso.
  const jaVendia = ref(false);
  let ultimo = null;
  let relogio = null;
  let fechada = false;
  const parar = () => {
    clearTimeout(relogio);
    relogio = null;
  };
  const comecou = () =>
    vende.value && sale.value.sells_text.trim() === ultimo?.texto.trim();
  const comoEsta = pedido => {
    if (pedido.status === 'trying') return 'tentando';
    // Ela cancelou: só o texto esperava.
    if (pedido.status === 'later') return '';
    return pedido.error === 'attendant_changed' ? 'mudou' : 'nao_deu';
  };
  const acompanhar = () => {
    parar();
    if (fechada || estado.value !== 'tentando') return;
    relogio = setTimeout(async () => {
      await relerSemErro();
      if (estado.value !== 'tentando') return;
      if (comecou()) {
        estado.value = '';
        aoComecar();
        return;
      }
      // Sem o pedido, alguém parou de vender ou começou com outro texto.
      const pedido = sale.value?.request;
      estado.value = pedido ? comoEsta(pedido) : '';
      acompanhar();
    }, RELER_MS);
  };
  // Quem volta à tela: o pedido que o servidor tem, com o texto dele. -> o texto, ou null sem pedido.
  const retomar = () => {
    parar();
    const pedido = sale.value?.request;
    jaVendia.value = vende.value;
    estado.value = pedido ? comoEsta(pedido) : '';
    ultimo = estado.value ? { texto: pedido.sells_text, deAntes: true } : null;
    acompanhar();
    return pedido ? pedido.sells_text : null;
  };
  const insistir = () => {
    parar();
    if (fechada) return;
    relogio = setTimeout(() => {
      // eslint-disable-next-line no-use-before-define
      if (estado.value === 'insistindo') tentarAgora();
    }, RELER_MS);
  };
  const deixarComOServidor = async pedido => {
    try {
      await comPrazo(
        ComentariosIaAPI.vender(alvo(), { ...pedido, depois: true })
      );
      // A resposta não traz o Painel: a próxima leitura diz como ficou.
      if (sale.value)
        painel.value = {
          ...painel.value,
          sale: {
            ...sale.value,
            request: { status: 'trying', sells_text: pedido.texto },
          },
        };
      return 'tentando';
    } catch {
      return navigator.onLine ? 'insistindo' : 'sem_internet';
    }
  };

  // true quando já vale. Falso: `estado` diz o que houve, ou `falha` traz o que o servidor recusou.
  const comecar = async ({ texto, cuidado, vendia = vende.value }) => {
    if (estado.value === 'indo') return false;
    parar();
    ultimo = { texto, cuidado, vendia };
    jaVendia.value = vendia;
    const deQuem = alvo().id;
    const pedido = { texto, cuidado, entry: quemEntra.value || undefined };
    estado.value = 'indo';
    const valeu = await vender(pedido);
    if (deQuem !== alvo().id) return false;
    if (valeu) {
      estado.value = '';
      return true;
    }
    if (falha.value === 'caiu') {
      const ficou = await deixarComOServidor(pedido);
      if (deQuem !== alvo().id) return false;
      estado.value = ficou;
      if (ficou === 'insistindo') insistir();
      else acompanhar();
      return false;
    }
    estado.value = ['mudou', 'sem_internet'].includes(falha.value)
      ? falha.value
      : '';
    // O que a tela dizia deixou de valer: ela lê de novo antes do próximo toque.
    if (estado.value !== 'sem_internet') await relerSemErro();
    return false;
  };
  const tentarAgora = async () => {
    // De outra visita, a tela só tem o texto: o resto ela monta de novo.
    if (ultimo?.deAntes) refazer(ultimo.texto);
    else if (ultimo) {
      if (await comecar(ultimo)) aoComecar();
      else aoFalhar();
    }
  };
  // Ela leu por que não começou: Seus posts não repete. Sem a marca, só continua lá.
  let lido = null;
  const viu = async () => {
    const pedido = sale.value?.request;
    if (pedido?.status !== 'failed' || pedido === lido) return;
    lido = pedido;
    try {
      await VendasNoDirectAPI.marcarVisto(alvo());
    } catch {
      lido = null;
    }
  };
  useEventListener(window, 'online', () => {
    if (estado.value === 'sem_internet') tentarAgora();
  });

  const mexendo = ref(false);
  const mexer = async chamada => {
    if (mexendo.value) return false;
    mexendo.value = true;
    try {
      await comPrazo(chamada());
      return true;
    } catch {
      return false;
    } finally {
      await relerSemErro();
      mexendo.value = false;
    }
  };
  const podeTirar = computed(
    () => Boolean(atendente.value && caixa.value) && mexeNosAgentes.value
  );
  const tirarDoDirect = () =>
    mexer(() =>
      VendasNoDirectAPI.tirarDoDirect(atendente.value.id, caixa.value)
    );
  const podePorDeVolta = computed(
    () => Boolean(quemEntra.value && caixa.value) && mexeNosAgentes.value
  );
  const porDeVolta = () =>
    mexer(() => VendasNoDirectAPI.porDeVolta(caixa.value, quemEntra.value));

  // O exemplo do texto mais novo: o pedido anterior é largado.
  let pedindo = null;
  const exemplo = async texto => {
    pedindo?.abort();
    pedindo = new AbortController();
    const { signal } = pedindo;
    try {
      const { data } = await ComentariosIaAPI.exemploDaVenda(
        alvo(),
        texto,
        signal
      );
      return signal.aborted ? null : data;
    } catch {
      return signal.aborted ? null : { status: 'unavailable' };
    }
  };
  const largar = () => {
    parar();
    pedindo?.abort();
    ultimo = null;
    estado.value = '';
  };
  // Mexeu no texto depois de uma falha: o que valia era o outro, e o botão volta a mandar este.
  const escreveu = texto => {
    if (!estado.value || estado.value === 'indo') return;
    if (texto.trim() !== ultimo?.texto.trim()) largar();
  };
  if (getCurrentScope())
    onScopeDispose(() => {
      fechada = true;
      largar();
    });

  return {
    sale,
    vende,
    jaVendia,
    disponivel,
    atendente,
    quemEntra,
    nome,
    soRecebe,
    estado,
    motivo,
    comecar,
    tentarAgora,
    retomar,
    escreveu,
    viu,
    pararDeVender,
    mexendo,
    mexeNosAgentes,
    podeTirar,
    tirarDoDirect,
    podePorDeVolta,
    porDeVolta,
    exemplo,
    largar,
  };
};
