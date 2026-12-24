<script setup>
import { ref, computed, watch, onBeforeUnmount, useTemplateRef } from 'vue';
import { useRoute } from 'vue-router';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { espacoDoGuia } from 'dashboard/composables/useEspacoDoGuia';
import { acharDestaque, botoesQueAbrem } from 'dashboard/helper/destaqueDoGuia';
import { BALAO, lugarDoBalao } from 'dashboard/helper/lugarDoBalao';

// Guia da Plataforma V2 — draws a pulsing ring + "é aqui" balloon anchored to a DOM element after the
// guide navigates. READ-ONLY: the overlay is pointer-events-none (never blocks/clicks for the user).
// Auto-dismiss on any click, Escape, or timeout; follows the element on scroll/resize.
// Nos Primeiros passos a luz fica (`fica`, #4087): só apaga quando a pessoa toca no lugar ou sai da tela.
const PAD = 6; // gap around the element
const BORDA = 4; // o anel nunca encosta na borda da janela
const GLOW =
  '0 0 0 4px rgba(39,129,246,0.30), 0 0 22px 6px rgba(39,129,246,0.55)';
const TIMEOUT_MS = 8000;
const DEDO = { abaixo: '👆', direita: '👈', esquerda: '👉' };
const DEDO_PARA_BAIXO = '👇';
const VIGIA_MS = 400;
const POLL_MS = 120;
const POLL_MAX = 60; // ~7.2s — gives data-heavy screens (reports/campaigns/CRM) time to render the target
const POLL_MAX_FICA = 1000; // ~2 min: a lista demorou, e a luz que fica ainda espera por ela
const POLL_ASSENTA = 12; // ~1.5s: até aqui, trocar de endereço é a própria tela se arrumando

const { state, clear } = useGuideHighlight();
const route = useRoute();

const box = ref(null); // { top, left, width, height } in viewport px
const balao = ref(null); // { lado, top, left }
const espera = ref(false); // o alvo ainda vai aparecer (`data-guia-espera`): não há onde tocar
const larguraDoBalao = ref(BALAO.largura);
const balaoNaTela = useTemplateRef('balaoNaTela');

let targetEl = null;
// O nome do destaque, quando o elemento apontado é só o botão que o mostra.
let escondido = null;
let pollTimer = null;
let dismissTimer = null;
let settleTimer = null;
let vigia = null;
let fica = false;
let tentativas = 0;
let estavaNaJanela = true;
let larguraDoLugar = 0;
let guiaEmbaixo = 0;
let resizeObs = null;
let listening = false;
// Declared up-front (real impl assigned below) so compute()/handlers can reference it without a
// use-before-define on the compute↔stop↔detach↔handlers cycle.
let stop = () => {};
let start = () => {};

// Onde a tela acaba: no celular, em cima da barra "ver os passos" do Guia.
const fimDaTela = () => window.innerHeight - espacoDoGuia.embaixo;
const noPonto = (x, y) => document.elementFromPoint?.(x, y);

// O alvo inteiro na janela. `folga`: o espaço em volta que também precisa caber.
const naJanela = (el, folga = 0) => {
  const { top, bottom } = el.getBoundingClientRect();
  return top >= folga && bottom <= fimDaTela() - folga;
};
// Com o anel em volta e sem nada na frente: não precisa rolar.
const aVista = el => {
  if (!naJanela(el, PAD + BORDA)) return false;
  const r = el.getBoundingClientRect();
  const x = r.left + r.width / 2;
  return [r.top + 2, r.bottom - 2].every(y => el.contains(noPonto(x, y)));
};

// Uma janela aberta por cima do alvo: a luz que fica espera ela fechar.
const coberto = el => {
  const r = el.getBoundingClientRect();
  const naFrente = noPonto(r.left + r.width / 2, r.top + r.height / 2);
  return Boolean(naFrente) && !el.contains(naFrente);
};

const compute = () => {
  if (!targetEl || targetEl.offsetParent === null) {
    // Espera o alvo voltar (a lista recarregou, o menu fechou).
    box.value = null;
    return;
  }
  if (fica && coberto(targetEl)) {
    box.value = null;
    return;
  }
  const r = targetEl.getBoundingClientRect();
  // Alvo maior que a janela: o anel abraça só a parte à vista, e o balão fica dentro dele.
  const pe = fimDaTela();
  const cobre = r.top < BORDA && r.bottom > pe - BORDA;
  const passaDoFim = r.top < pe && r.bottom > pe;
  const topo = cobre ? BORDA : r.top - PAD;
  const fim = cobre || passaDoFim ? pe - BORDA : r.bottom + PAD;
  const esquerda = Math.max(BORDA, r.left - PAD);
  box.value = {
    top: topo,
    left: esquerda,
    width: Math.min(window.innerWidth - BORDA, r.right + PAD) - esquerda,
    height: fim - topo,
  };
  espera.value = targetEl.hasAttribute('data-guia-espera');
  balao.value = lugarDoBalao(box.value, larguraDoBalao.value, pe);
};

const larguraEmVolta = el => el.parentElement?.clientWidth;
const mesmoEspaco = () =>
  larguraEmVolta(targetEl) === larguraDoLugar &&
  espacoDoGuia.embaixo === guiaEmbaixo;
const guardarEspaco = () => {
  larguraDoLugar = larguraEmVolta(targetEl);
  guiaEmbaixo = espacoDoGuia.embaixo;
};
// Com a tela do mesmo tamanho, quem tira o lugar da janela é a pessoa, rolando. O balão do Guia na frente dele não conta.
const notarSeEstaNaJanela = () => {
  if (targetEl && mesmoEspaco()) estavaNaJanela = naJanela(targetEl);
};
const onScrollResize = () => {
  notarSeEstaNaJanela();
  compute();
};
const noBotaoQueAbre = target => escondido && targetEl?.contains(target);
// Mexer no Guia (ler os passos) não apaga o "é aqui".
const noGuia = target => Boolean(target?.closest?.('[data-guia-na-tela]'));
const onPointerDown = ({ target }) => {
  if (noBotaoQueAbre(target) || noGuia(target)) return;
  if (!fica || (!espera.value && targetEl?.contains(target))) stop();
};
// Acionou o botão que abre o menu (mouse, toque ou teclado): o "é aqui" segue
// para o que aparecer, o item ou o próximo botão do caminho.
const onClick = ({ target }) => {
  if (noBotaoQueAbre(target)) {
    start(escondido, { fica, jaVistos: botoesQueAbrem(escondido) });
  }
};
const onKeydown = e => {
  if (e.key === 'Escape') stop();
};

const attach = () => {
  if (listening) return;
  listening = true;
  window.addEventListener('scroll', onScrollResize, true);
  window.addEventListener('resize', onScrollResize);
  window.addEventListener('pointerdown', onPointerDown, true);
  window.addEventListener('click', onClick, true);
  window.addEventListener('keydown', onKeydown, true);
  // Reposition when the page reflows after the highlight shows (e.g. async data loads shift layout).
  if (typeof ResizeObserver !== 'undefined') {
    resizeObs = new ResizeObserver(() => compute());
    resizeObs.observe(document.body);
  }
};

const detach = () => {
  if (!listening) return;
  listening = false;
  window.removeEventListener('scroll', onScrollResize, true);
  window.removeEventListener('resize', onScrollResize);
  window.removeEventListener('pointerdown', onPointerDown, true);
  window.removeEventListener('click', onClick, true);
  window.removeEventListener('keydown', onKeydown, true);
  if (resizeObs) {
    resizeObs.disconnect();
    resizeObs = null;
  }
};

const parar = () => {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
  if (dismissTimer) {
    clearTimeout(dismissTimer);
    dismissTimer = null;
  }
  if (settleTimer) {
    clearTimeout(settleTimer);
    settleTimer = null;
  }
  if (vigia) {
    clearInterval(vigia);
    vigia = null;
  }
  detach();
  targetEl = null;
  escondido = null;
  fica = false;
  box.value = null;
};
// Enquanto a luz procura ou está acesa, o nome dela fica no estado: a tela sabe o que a pessoa veio buscar.
stop = () => {
  parar();
  clear();
};

const trazer = el => {
  if (aVista(el)) return;
  const cabe = el.getBoundingClientRect().height < fimDaTela();
  el.scrollIntoView?.({
    block: cabe ? 'center' : 'start',
    behavior: 'smooth',
  });
};

// O painel do Guia abriu ou fechou e as linhas quebraram de outro jeito, ou os passos dele subiram no pé do celular, e o
// lugar saiu da vista: ele volta.
// Se foi a pessoa que rolou, a tela fica onde ela deixou.
const trazerDeVolta = () => {
  notarSeEstaNaJanela();
  if (mesmoEspaco()) return;
  const soAbriuEspaco =
    larguraEmVolta(targetEl) === larguraDoLugar &&
    espacoDoGuia.embaixo < guiaEmbaixo;
  guardarEspaco();
  if (estavaNaJanela && !soAbriuEspaco) trazer(targetEl);
};

// A luz acompanha o alvo: anda com ele quando o painel do Guia abre ou fecha ao lado, some se a tela recarrega e volta
// com ele, e passa do botão que abre para o lugar, se ele apareceu. A que fica também some embaixo de uma janela, e apaga
// quando a pessoa já está no lugar (o campo com o cursor).
const acompanhar = anchor => {
  // Perdeu a marca: o lugar agora é outro (a primeira conversa chegou, e o aviso de lista vazia continua na tela).
  const perdido =
    targetEl.offsetParent === null ||
    (!escondido && !targetEl.matches(`[data-guia~="${anchor}"]`));
  const achado = (perdido || escondido) && acharDestaque(anchor);
  if (achado && (perdido || !achado.abre)) {
    targetEl = achado.elemento;
    if (escondido) trazer(targetEl);
    escondido = achado.abre ? anchor : null;
  } else if (perdido) {
    box.value = null;
    return;
  }
  if (fica && !escondido && targetEl.contains(document.activeElement)) {
    stop();
    return;
  }
  trazerDeVolta();
  compute();
};

start = (anchor, { fica: semPrazo = false, jaVistos } = {}) => {
  parar();
  if (!anchor) return;
  fica = semPrazo;
  tentativas = 0;
  if (fica) attach(); // Esc vale também enquanto a tela carrega
  pollTimer = setInterval(() => {
    tentativas += 1;
    const achado = acharDestaque(anchor, jaVistos);
    if (achado) {
      const el = achado.elemento;
      clearInterval(pollTimer);
      pollTimer = null;
      targetEl = el;
      escondido = achado.abre ? anchor : null;
      trazer(el);
      estavaNaJanela = true;
      guardarEspaco();
      compute();
      attach();
      settleTimer = setTimeout(compute, 350); // recompute after smooth scroll settles
      vigia = setInterval(() => acompanhar(anchor), VIGIA_MS);
      if (!fica) dismissTimer = setTimeout(stop, TIMEOUT_MS);
    } else if (tentativas >= (fica ? POLL_MAX_FICA : POLL_MAX)) {
      stop(); // element never appeared — clear timers + store state, no stale anchor left behind
    }
  }, POLL_MS);
};

const ringStyle = computed(() =>
  box.value
    ? {
        top: `${box.value.top}px`,
        left: `${box.value.left}px`,
        width: `${box.value.width}px`,
        height: `${box.value.height}px`,
      }
    : {}
);

const balloonStyle = computed(() =>
  balao.value
    ? {
        top: `${(balao.value.top + balao.value.bottom) / 2}px`,
        left: `${(balao.value.left + balao.value.right) / 2}px`,
      }
    : {}
);

// O balão mede o próprio texto e se acomoda.
watch(
  [balao, espera],
  () => {
    const largura = balaoNaTela.value?.offsetWidth;
    if (!largura || largura === larguraDoBalao.value) return;
    larguraDoBalao.value = largura;
    compute();
  },
  { flush: 'post' }
);
watch(
  () => state.nonce,
  () => start(state.anchor, { fica: state.fica })
);
// Saiu da tela: a luz que fica apaga, ou desiste de esperar.
watch(
  () => route?.path,
  () => {
    if (fica && (targetEl || tentativas > POLL_ASSENTA)) stop();
  }
);

onBeforeUnmount(stop);
</script>

<template>
  <div class="fixed inset-0 z-[10000] pointer-events-none">
    <template v-if="box">
      <div
        class="absolute rounded-xl border-2 border-n-blue-9/60 animate-ping motion-reduce:animate-none"
        :style="ringStyle"
      />
      <div
        class="absolute rounded-xl border-[3px] border-n-blue-9 animate-pulse motion-reduce:animate-none"
        :style="{ ...ringStyle, boxShadow: GLOW }"
      />
      <div
        ref="balaoNaTela"
        class="absolute -translate-x-1/2 -translate-y-1/2 bg-n-blue-11 text-white dark:bg-n-blue-9 dark:text-n-slate-1 text-sm font-semibold px-3 py-1 rounded-lg shadow-lg whitespace-nowrap"
        :style="balloonStyle"
      >
        <template v-if="espera">
          {{ $t('AUTONOMIA_GUIDE.HIGHLIGHT_SOON') }}
        </template>
        <template v-else>
          {{ DEDO[balao.lado] || DEDO_PARA_BAIXO }}
          {{ $t('AUTONOMIA_GUIDE.HIGHLIGHT_HERE') }}
        </template>
      </div>
    </template>
  </div>
</template>
