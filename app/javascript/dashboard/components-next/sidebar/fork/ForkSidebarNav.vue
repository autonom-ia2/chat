<script setup>
import { basicoDaTrilhaConcluido, passosPendentes } from './trilhaBasica';
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useWindowSize } from '@vueuse/core';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAccount } from 'dashboard/composables/useAccount';
import { useBrandedSidebar } from 'dashboard/composables/useBrandedSidebar';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useOnboardingTrail } from 'dashboard/composables/useOnboardingTrail';
import { focusableIn } from 'dashboard/components-next/CampaignJourney/useModalFocus';
import { useSidebarContext } from '../provider';
import { acharAtivo, organizeForkMenu } from '../forkSidebarMenu';
import { publicarMenu } from './menuPublicado';
import { temaDoMenu } from './tema';
import ForkSidebarItem from './ForkSidebarItem.vue';
import ForkSidebarIcone from './ForkSidebarIcone.vue';
import ForkSidebarRecolher from './ForkSidebarRecolher.vue';
import ForkSidebarSeta from './ForkSidebarSeta.vue';
import DestaqueNoMenu from './DestaqueNoMenu.vue';
import { pilulaDaCotacao } from './pilulaDaCotacao';
import {
  aquiNoMenu,
  jaNasceram,
  nasceu,
} from 'dashboard/components-next/onboarding/com-guia/menuQueNasce';
import {
  CHAVE_DOS_FECHADOS,
  destaqueParaMostrar,
  rotaDoDestaque,
} from './destaqueNoMenu';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { LocalStorage } from 'shared/helpers/localStorage';
import { TELA_MEDIA_DE, useLarguraDoMenu } from './useLarguraDoMenu';
import { ehTelaDeTrabalho, useRecolherSozinho } from './useRecolherSozinho';
import { usePainelDoContatoRecolhido } from './usePainelDoContatoRecolhido';
import { useSetasDeRolagem } from './useSetasDeRolagem';
import { useFocoAoAlternar, useFocoDasSetas } from './useFocoNoMenu';

// Menu lateral novo (#1617). Recebe a lista que o Sidebar.vue já monta e só reorganiza (forkSidebarMenu.js).
// Fica no lugar da <nav> de sempre quando a flag `menu_lateral_novo` está ligada na conta.
const props = defineProps({
  itens: { type: Array, required: true },
  // Celular com a gaveta aberta: o foco fica preso dentro dela e o Esc fecha.
  gavetaAberta: { type: Boolean, default: false },
  // O elemento do topo do Sidebar.vue que recebe o botão Recolher (#3661).
  alvoDoRecolher: { type: Object, default: null },
});

const emit = defineEmits(['fechar']);

const ID_DA_LISTA = 'fork-menu-lista';

const { t } = useI18n();
const route = useRoute();
const store = useStore();
const { accountScopedRoute, currentAccount } = useAccount();
const { isAdmin } = useAdmin();
const { uiSettings, updateUISettings } = useUISettings();
const { isAllowed, resolvePath, isCollapsed, sidebarWidth } =
  useSidebarContext();
const { brandedColor } = useBrandedSidebar();
const tema = computed(() => temaDoMenu(Boolean(brandedColor.value)));

// Primeiros passos mora num cartão em Configurações (#3661). Enquanto o básico da trilha não está feito, a pílula
// "Falta N passos" vai no item Configurações, que leva ao cartão (ver trilhaBasica.js).
const trilha = useOnboardingTrail();
const temPrimeirosPassos = computed(() =>
  props.itens.some(item => item.name === 'FirstSteps')
);
const pendentes = computed(() => passosPendentes(trilha.passos.value));
const basicoConcluido = computed(() =>
  basicoDaTrilhaConcluido(trilha.passos.value)
);
watch(
  temPrimeirosPassos,
  valor => {
    if (valor) trilha.carregar();
  },
  { immediate: true }
);

const organizado = computed(() =>
  organizeForkMenu(props.itens, {
    t,
    accountScopedRoute,
  })
);

watch(() => props.itens, publicarMenu, { immediate: true });

// O que a pessoa pode abrir: a mesma checagem de rota do menu de sempre (permissão, flag, instalação).
const podeAbrir = item => Boolean(item.to) && isAllowed(item.to);
const filtrar = item => {
  if (!item.children) return podeAbrir(item) ? item : null;
  const children = item.children
    .map(filho => filtrar(filho))
    .filter(filho => filho && (!filho.children || filho.children.length));
  return children.length ? { ...item, children } : null;
};
const visiveis = lista => lista.filter(nasceu).map(filtrar).filter(Boolean);

const topo = computed(() => visiveis(organizado.value.topo));
const grupos = computed(() =>
  organizado.value.grupos
    .map(grupo => ({ ...grupo, itens: visiveis(grupo.itens) }))
    .filter(grupo => grupo.itens.length)
);
const rodape = computed(() => visiveis(organizado.value.rodape));

const todos = computed(() => [
  ...topo.value,
  ...grupos.value.flatMap(grupo => grupo.itens),
  ...rodape.value,
]);
// No primeiro acesso, o item marcado é a área que o Guia está montando (#4087).
const ativa = computed(() => {
  if (!aquiNoMenu.value) return acharAtivo(todos.value, route, resolvePath);
  const item = todos.value.find(({ name }) => name === aquiNoMenu.value);
  return item ? { item, folha: item.children ? null : item } : null;
});

// Grupos começam fechados e só abrem no clique (#1661, pedido do Rodrigo): abrir sozinho empurrava os outros grupos
// para fora da tela. Um aberto por vez. O grupo fechado que contém a tela atual continua realçado.
const abertoNome = ref(null);
const alternar = nome => {
  abertoNome.value = abertoNome.value === nome ? null : nome;
};

const contagemDe = item => {
  const chave = item.getterKeys?.count;
  return chave ? Number(store.getters[chave]) || 0 : 0;
};
const pendenciaDe = item =>
  item.name === 'Settings' &&
  !jaNasceram.value &&
  temPrimeirosPassos.value &&
  !basicoConcluido.value &&
  pendentes.value > 0
    ? t(
        'FORK_SIDEBAR.FALTAM_PASSOS',
        { count: pendentes.value },
        pendentes.value
      )
    : '';

// #3719 PR 4 (decisão 8): a pílula do item Cotação e o cartão "Destaque no menu" (pilulaDaCotacao.js,
// destaqueNoMenu.js). A situação vem da conta; o cartão, do aviso da plataforma.
const pilulaDe = item =>
  item.name === 'Insurance'
    ? pilulaDaCotacao(currentAccount.value?.autonomia_insurance_menu, t)
    : null;
const destaque = computed(() => {
  if (jaNasceram.value) return null;
  const config = store.getters['globalConfig/get'] || {};
  return destaqueParaMostrar({
    destaques: config.menuHighlights,
    conta: currentAccount.value,
    administrador: isAdmin.value,
    cotacaoNoAr: config.insuranceQuotingEnabled === true,
    fechados: uiSettings.value?.[CHAVE_DOS_FECHADOS],
  });
});
const fecharDestaque = id => {
  const fechados = uiSettings.value?.[CHAVE_DOS_FECHADOS] || [];
  updateUISettings({ [CHAVE_DOS_FECHADOS]: [...fechados, id] });
};

// Largura: 256px aberto, botão e atalho para recolher, recolhido sozinho em tela média sem escolha.
// Nas telas de trabalho (#1781) o menu recolhe sozinho em 30 s; no celular vale a gaveta de sempre.
const { width: larguraDaJanela } = useWindowSize();
const telaDeTrabalho = computed(
  () => larguraDaJanela.value >= TELA_MEDIA_DE && ehTelaDeTrabalho(route.name)
);
const {
  alternar: alternarLargura,
  anuncio,
  recolherSemSalvar,
  aplicar,
} = useLarguraDoMenu({
  sidebarWidth,
  isCollapsed,
  uiSettings,
  updateUISettings,
  telaDeTrabalho,
});
const raiz = ref(null);
const recolherSozinho = useRecolherSozinho({
  route,
  telaDeTrabalho,
  isCollapsed,
  recolher: recolherSemSalvar,
  restaurar: aplicar,
  raiz,
});
useFocoAoAlternar({ raiz, idDaLista: ID_DA_LISTA, isCollapsed });
usePainelDoContatoRecolhido({
  route,
  uiSettings,
  updateUISettings,
  carregado: computed(() => Boolean(store.getters.getCurrentUser?.id)),
});

// Gaveta do celular: foco preso, Esc fecha, foco volta para quem abriu.
let quemAbriu = null;
const gaveta = () => raiz.value?.closest('aside');
const aoTeclar = evento => {
  if (evento.key === 'Escape') {
    evento.preventDefault();
    emit('fechar');
    return;
  }
  if (evento.key !== 'Tab') return;
  const itens = focusableIn(gaveta());
  if (!itens.length) return;
  const primeiro = itens[0];
  const ultimo = itens[itens.length - 1];
  const fora = !gaveta()?.contains(document.activeElement);
  if (evento.shiftKey && (document.activeElement === primeiro || fora)) {
    evento.preventDefault();
    ultimo.focus();
  } else if (!evento.shiftKey && (document.activeElement === ultimo || fora)) {
    evento.preventDefault();
    primeiro.focus();
  }
};
watch(
  () => props.gavetaAberta,
  async aberta => {
    if (aberta) {
      quemAbriu = document.activeElement;
      document.addEventListener('keydown', aoTeclar);
      await nextTick();
      // `preventScroll`: quem decide a rolagem da lista é a gaveta (a Cotação à vista), não o foco.
      raiz.value
        ?.querySelector('a[href], button')
        ?.focus({ preventScroll: true });
      return;
    }
    document.removeEventListener('keydown', aoTeclar);
    if (quemAbriu?.isConnected) quemAbriu.focus();
    quemAbriu = null;
  },
  // `immediate`: o menu novo pode montar com a gaveta já aberta (`v-if="forkMenuOn"` no Sidebar.vue, no primeiro
  // carregamento). Sem isso ela ficava sem Esc e sem o foco preso.
  { immediate: true }
);
onBeforeUnmount(() => document.removeEventListener('keydown', aoTeclar));

// O menu não rola sozinho na troca de tela (#1781): só a pessoa rola. A borda avisa quando tem mais.
const lista = ref(null);
const conteudo = ref(null);
const setas = useSetasDeRolagem(lista, conteudo, () => route.path);
useFocoDasSetas({
  raiz,
  lista,
  acima: setas.acima,
  abaixo: setas.abaixo,
});

// #3719 PR 4: ao abrir a gaveta do celular, o item Cotação fica à vista. Âmbar (último dia grátis, em pausa) pede
// ação: sempre. Verde (dias grátis) só avisa: uma vez por situação neste aparelho (a oferta, cada dia da contagem), para não tirar Conversas e Contatos
// da vista a cada abertura. É a pessoa abrindo o menu, não a troca de tela (#1781): a regra de não rolar sozinho continua.
const CHAVE_COTACAO_VISTA = 'autonomia:menu:cotacao-verde-vista';
// Rola depois que a gaveta para de deslizar (`transitionend` do `transform` dela) e procura o item na hora: no meio
// do deslize, ou com um item guardado antes de o menu se redesenhar, não rolava nada no celular.
const RESERVA_DO_DESLIZE = 600;
// A situação, não o texto da pílula: no primeiro instante o painel ainda está no idioma padrão ("4 free days").
const situacaoDaCotacao = computed(() => {
  const menu = currentAccount.value?.autonomia_insurance_menu;
  return menu?.pilula ? `${menu.pilula}:${menu.dias ?? ''}` : null;
});
let rolouNestaAbertura = false;
let gavetaParada = false;
let pararDeEsperar = () => {};
const rolarAteACotacao = () => {
  const caixa = lista.value;
  const pilula = caixa?.querySelector('[data-pilula]');
  const item = pilula?.closest('li');
  if (!item || rolouNestaAbertura) return;
  rolouNestaAbertura = true;
  // Guarda a situação, não "já vi": a oferta e cada dia da contagem rolam uma vez cada.
  const verde = pilula.dataset.tom !== 'ambar';
  const situacao = situacaoDaCotacao.value;
  if (verde && LocalStorage.get(CHAVE_COTACAO_VISTA) === situacao) return;
  if (verde) LocalStorage.set(CHAVE_COTACAO_VISTA, situacao);
  // Rola só a lista: `scrollIntoView` podia mexer na página de trás.
  const c = caixa.getBoundingClientRect();
  const r = item.getBoundingClientRect();
  caixa.scrollTop += r.top - c.top - (c.height - r.height) / 2;
};
const quandoAGavetaParar = feito => {
  const aside = gaveta();
  const semAnimacao = window.matchMedia?.(
    '(prefers-reduced-motion: reduce)'
  )?.matches;
  if (!aside || semAnimacao) {
    nextTick(feito);
    return () => {};
  }
  let reserva = null;
  const terminou = evento => {
    if (
      evento &&
      (evento.target !== aside || evento.propertyName !== 'transform')
    )
      return;
    aside.removeEventListener('transitionend', terminou);
    clearTimeout(reserva);
    feito();
  };
  aside.addEventListener('transitionend', terminou);
  // Reserva: se o `transitionend` não vier (transição cortada no meio), não fica sem rolar.
  reserva = setTimeout(() => terminou(), RESERVA_DO_DESLIZE);
  return () => {
    aside.removeEventListener('transitionend', terminou);
    clearTimeout(reserva);
  };
};
watch(
  () => props.gavetaAberta,
  aberta => {
    pararDeEsperar();
    rolouNestaAbertura = false;
    gavetaParada = false;
    if (!aberta) return;
    pararDeEsperar = quandoAGavetaParar(() => {
      // A espera da animação reduzida (um nextTick) não se cancela: confere se ela ainda está aberta.
      if (!props.gavetaAberta) return;
      gavetaParada = true;
      rolarAteACotacao();
    });
  },
  // `immediate`: este menu só monta quando as funções da conta chegam (`v-if="forkMenuOn"` no Sidebar.vue). No
  // primeiro carregamento a gaveta já pode estar aberta com o menu antigo, e aí ele nasce com ela aberta.
  { immediate: true }
);
// A situação que chega com a gaveta já aberta (a conta ainda carregando no primeiro toque) também rola.
watch(situacaoDaCotacao, () => {
  if (gavetaParada) nextTick(rolarAteACotacao);
});
onBeforeUnmount(() => pararDeEsperar());

const navegou = () => {
  recolherSozinho.depoisDoClique();
  if (props.gavetaAberta) emit('fechar');
};
</script>

<template>
  <div
    ref="raiz"
    data-menu-novo
    class="flex flex-col flex-grow min-h-0 min-w-0"
    @mouseover="recolherSozinho.entrar"
    @mouseleave="recolherSozinho.sair"
    @focusin="recolherSozinho.focoEntrou"
    @focusout="recolherSozinho.focoSaiu"
  >
    <div v-if="gavetaAberta" class="flex justify-end px-3 pb-1">
      <button
        type="button"
        data-fechar-gaveta
        class="inline-flex items-center gap-2 px-3 text-[0.9375rem] rounded-xl min-h-11"
        :class="[tema.foco, tema.texto, tema.passar]"
        @click="emit('fechar')"
      >
        <span class="i-lucide-x size-5" aria-hidden="true" />
        {{ t('FORK_SIDEBAR.FECHAR_GAVETA') }}
      </button>
    </div>
    <div class="relative flex flex-col flex-grow min-h-0">
      <nav
        :id="ID_DA_LISTA"
        ref="lista"
        tabindex="-1"
        :aria-label="t('FORK_SIDEBAR.MENU')"
        class="flex-grow min-h-0 overflow-y-auto overflow-x-hidden [scrollbar-width:thin]"
        :class="isCollapsed ? 'px-1.5 pb-3' : 'ps-3 pe-1 pb-4'"
      >
        <div ref="conteudo">
          <ul
            v-if="topo.length"
            class="grid gap-0.5 m-0 p-0 mb-3 list-none"
            :class="{ 'justify-items-center': isCollapsed }"
          >
            <template v-for="item in topo" :key="item.name">
              <ForkSidebarIcone
                v-if="isCollapsed"
                :item="item"
                :ativa="ativa"
                :tema="tema"
                :pendencia="pendenciaDe(item)"
              />
              <ForkSidebarItem
                v-else
                :item="item"
                :ativa="ativa"
                :tema="tema"
                :aberto="abertoNome === item.name"
                :pendencia="pendenciaDe(item)"
                @alternar="alternar"
                @navegou="navegou"
              />
            </template>
          </ul>
          <section
            v-for="grupo in grupos"
            :key="grupo.id"
            :aria-labelledby="
              isCollapsed ? undefined : `fork-grupo-${grupo.id}`
            "
            :aria-label="isCollapsed ? grupo.label : undefined"
            class="grid gap-1 mt-4 first-of-type:mt-1"
          >
            <h2
              v-if="!isCollapsed"
              :id="`fork-grupo-${grupo.id}`"
              class="m-0 px-3 pb-1 text-sm font-semibold leading-5"
              :class="tema.tituloGrupo"
            >
              {{ grupo.label }}
            </h2>
            <hr
              v-else
              aria-hidden="true"
              class="w-6 mx-auto my-1 border-t"
              :class="tema.linha"
            />
            <ul
              class="grid gap-0.5 m-0 p-0 list-none"
              :class="{ 'justify-items-center': isCollapsed }"
            >
              <template v-for="item in grupo.itens" :key="item.name">
                <ForkSidebarIcone
                  v-if="isCollapsed"
                  :item="item"
                  :ativa="ativa"
                  :tema="tema"
                  :contagem="contagemDe(item)"
                  :pilula="pilulaDe(item)"
                />
                <ForkSidebarItem
                  v-else
                  :item="item"
                  :ativa="ativa"
                  :tema="tema"
                  :aberto="abertoNome === item.name"
                  :contagem="contagemDe(item)"
                  :pilula="pilulaDe(item)"
                  @alternar="alternar"
                  @navegou="navegou"
                />
              </template>
            </ul>
          </section>
        </div>
      </nav>
      <div
        v-if="setas.acima.value"
        data-esmaecido-cima
        aria-hidden="true"
        class="absolute inset-x-0 top-0 h-11 to-transparent opacity-95 pointer-events-none z-[1]"
        :class="tema.esmaecidoCima"
      />
      <div
        v-if="setas.abaixo.value"
        data-esmaecido-baixo
        aria-hidden="true"
        class="absolute inset-x-0 bottom-0 h-11 to-transparent opacity-95 pointer-events-none z-[1]"
        :class="tema.esmaecidoBaixo"
      />
      <ForkSidebarSeta
        lado="acima"
        :visivel="setas.acima.value"
        :contagem="setas.itensAcima.value"
        :respirando="setas.respirando.value.acima"
        :controla="ID_DA_LISTA"
        :tema="tema"
        @rolar="setas.rolarParaCima"
      />
      <ForkSidebarSeta
        lado="abaixo"
        :visivel="setas.abaixo.value"
        :contagem="setas.itensAbaixo.value"
        :respirando="setas.respirando.value.abaixo"
        :controla="ID_DA_LISTA"
        :tema="tema"
        @rolar="setas.rolarParaBaixo"
      />
    </div>
    <!-- Fixo acima do rodapé, fora da lista que rola: no fim da lista ele só aparecia para quem rolasse o menu. -->
    <DestaqueNoMenu
      v-if="destaque && !isCollapsed"
      :destaque="destaque"
      :destino="accountScopedRoute(rotaDoDestaque(destaque))"
      :tema="tema"
      @fechar="fecharDestaque"
      @navegou="navegou"
    />
    <ul
      v-if="rodape.length"
      data-menu-rodape
      class="relative z-10 grid gap-0.5 m-0 list-none border-t py-2"
      :class="[
        tema.linha,
        isCollapsed ? 'px-1.5 justify-items-center' : 'px-3',
      ]"
    >
      <template v-for="item in rodape" :key="item.name">
        <ForkSidebarIcone
          v-if="isCollapsed"
          :item="item"
          :ativa="ativa"
          :tema="tema"
          :pendencia="pendenciaDe(item)"
        />
        <ForkSidebarItem
          v-else
          :item="item"
          :ativa="ativa"
          :tema="tema"
          :pendencia="pendenciaDe(item)"
          @navegou="navegou"
        />
      </template>
    </ul>
    <!-- #3661: o Recolher mora no topo, ao lado do nome da conta. O alvo é o próprio elemento do Sidebar.vue, não um
      seletor com `defer` (#4067): no Vue 3.5.12, se o menu se redesenha antes de o `defer` achar o alvo, ele fica nulo
      para sempre, e o botão ficava preso aqui embaixo, invisível, abrindo um buraco sob Configurações. -->
    <Teleport v-if="alvoDoRecolher" :to="alvoDoRecolher">
      <!-- Fora da raiz no DOM (Teleport), então repete aqui os eventos que pausam o "recolher sozinho". -->
      <ForkSidebarRecolher
        :recolhido="isCollapsed"
        :controla="ID_DA_LISTA"
        :tema="tema"
        :progresso="recolherSozinho.progresso.value"
        :sem-animacao="recolherSozinho.reduzido.value"
        @alternar="alternarLargura"
        @mouseover="recolherSozinho.entrar"
        @mouseleave="recolherSozinho.sair"
        @focusin="recolherSozinho.focoEntrou"
        @focusout="recolherSozinho.focoSaiu"
      />
    </Teleport>
    <p class="sr-only" aria-live="polite">{{ anuncio ? t(anuncio) : '' }}</p>
  </div>
</template>
