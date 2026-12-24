<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useElementBounding, useWindowSize } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';
import { useBrandedSidebar } from 'dashboard/composables/useBrandedSidebar';
import { useMapGetter } from 'dashboard/composables/store';
import { useGuiaDescoberta } from './useGuiaDescoberta';
import { useLugarVazio } from './useLugarVazio';
import GuideDot from './GuideDot.vue';
import { useAvisosDoGuia } from './useAvisosDoGuia';

// #697 — entrada do "Guia da Plataforma" no pé da barra lateral, acima do perfil (só
// computador; no celular é a bolinha do AutonomiaGuideLauncher). Aqui ela tem lugar
// próprio e não cobre nenhum controle da tela, como fazia o botão flutuante no canto.
// Com a barra recolhida vira só o ícone. O balão de apresentação sai para o lado de
// fora da barra, apontando para o botão.
const props = defineProps({
  isCollapsed: { type: Boolean, default: false },
  // Menu novo (#4067): o botão tem as medidas do item Configurações, que fica logo acima (ForkSidebarItem.vue).
  menuNovo: { type: Boolean, default: false },
});

const {
  guiaDisponivel,
  painelAberto,
  mostrarIntro,
  mostrarPonto,
  entendi,
  depois,
  alternarGuia,
} = useGuiaDescoberta();

const botaoRef = ref(null);

// #935 — a bolinha conta os avisos novos, e o nome do botão diz quantos.
const { t } = useI18n();
const { quantidade: avisosNovos, carregar: carregarAvisos } = useAvisosDoGuia();
const accountId = useMapGetter('getCurrentAccountId');
const nomeAcessivel = computed(() =>
  avisosNovos.value > 0
    ? t(
        'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL',
        { count: avisosNovos.value },
        avisosNovos.value
      )
    : t('AUTONOMIA_GUIDE.LAUNCHER_LABEL')
);
onMounted(carregarAvisos);
watch(accountId, carregarAvisos);

// Quando o painel fecha (pelo X dele ou pelo Esc), o foco volta para este botão, senão
// fica no nada e quem usa teclado recomeça do topo da página.
watch(painelAberto, async (aberto, estavaAberto) => {
  if (aberto || !estavaAberto) return;
  await nextTick();
  botaoRef.value?.$el?.focus();
});

// Barra com cor de marca: as regras `.sidebar-branded :deep(...)` do Sidebar.vue repintam
// `.bg-n-brand` de branco a 70% — com o texto branco do botão azul, ele ficava cinza e
// parecendo desativado. Nesse caso o botão é branco sólido com o texto na cor da barra.
// A variante ghost não traz nenhuma classe que aquelas regras alcancem.
const { brandedColor } = useBrandedSidebar();
const temMarca = computed(() => Boolean(brandedColor.value));
const aparenciaDoBotao = computed(() => {
  if (!temMarca.value) {
    if (!painelAberto.value) return { variant: 'solid', classe: '' };
    // No tom de sempre, o texto sobre o azul claro fica com contraste 4,05 (o mínimo é 4,5).
    return {
      variant: 'faded',
      classe: props.menuNovo ? '!text-n-blue-12' : '',
    };
  }
  // No menu novo, branco cheio quer dizer "você está aqui". O Guia, colado em Configurações, fica só com o contorno.
  if (props.menuNovo) {
    return {
      variant: 'ghost',
      classe: [
        '!text-white ring-1 ring-inset ring-white/40',
        painelAberto.value
          ? '!bg-white/15 hover:!bg-white/20'
          : '!bg-transparent hover:!bg-white/10',
      ],
    };
  }
  return {
    variant: 'ghost',
    classe: painelAberto.value
      ? '!bg-white/15 !text-white hover:!bg-white/20'
      : '!bg-white !text-[var(--sidebar-background-color)] hover:!bg-white/90',
  };
});

// No menu novo, sem Configurações acima (`data-menu-rodape`, do ForkSidebarNav), a linha e o respiro do rodapé ficam
// aqui: a lista não encosta no botão (#4067). `pb-1` soma com o `gap-1` do rodapé e dá 8 px até a linha de baixo.
const classesDaCaixa = computed(() => {
  if (!props.menuNovo) return ['px-1', props.isCollapsed && 'justify-center'];
  return [
    'pb-1 border-t pt-2 border-n-weak group-has-[[data-menu-rodape]]/menu:border-t-0 group-has-[[data-menu-rodape]]/menu:pt-0',
    props.isCollapsed ? 'px-1.5' : 'px-3',
  ];
});
const classesDoTamanho = computed(() => {
  if (!props.menuNovo) return ['!h-10', props.isCollapsed ? '!w-10' : 'w-full'];
  return [
    '!h-11 !rounded-xl',
    props.isCollapsed ? '!w-11' : 'w-full !px-3 !gap-3 !text-[0.9375rem]',
  ];
});

// O balão vai para o <body> (Teleport): dentro da barra, as mesmas regras de marca o
// deixavam transparente e com texto branco sobre a página. Fora dela, ele segue o
// botão pela posição na tela, inclusive quando a barra é recolhida ou redimensionada.
const isRTL = useMapGetter('accounts/isRTL');
const { width: larguraDaJanela, height: alturaDaJanela } = useWindowSize();
const retangulo = useElementBounding(computed(() => botaoRef.value?.$el));
const DISTANCIA_DO_BOTAO = 12;
const posicaoDoBalao = computed(() => {
  const lado = isRTL.value
    ? {
        right: `${larguraDaJanela.value - retangulo.left.value + DISTANCIA_DO_BOTAO}px`,
      }
    : { left: `${retangulo.right.value + DISTANCIA_DO_BOTAO}px` };
  return {
    ...lado,
    bottom: `${alturaDaJanela.value - retangulo.bottom.value}px`,
  };
});
// Mudar a largura da barra (recolher) mexe no botão: pede a posição de novo.
watch(
  () => props.isCollapsed,
  () => nextTick(retangulo.update)
);

// #4178 — montado e invisível, o balão já tem tamanho; aparece quando o lugar dele está vazio.
const route = useRoute();
const balaoRef = ref(null);
const lugarDoBalaoVazio = useLugarVazio(balaoRef, {
  ativo: mostrarIntro,
  pagina: () => route.path,
  barraLateral: () => botaoRef.value?.$el?.closest('aside'),
});
</script>

<template>
  <div
    v-if="guiaDisponivel"
    class="relative hidden md:flex w-full"
    :class="classesDaCaixa"
  >
    <div class="relative" :class="isCollapsed ? '' : 'w-full'">
      <Button
        ref="botaoRef"
        data-guia-abrir
        :label="isCollapsed ? undefined : $t('AUTONOMIA_GUIDE.LAUNCHER_LABEL')"
        :title="nomeAcessivel"
        :aria-label="nomeAcessivel"
        :aria-expanded="painelAberto"
        color="blue"
        :variant="aparenciaDoBotao.variant"
        :justify="isCollapsed ? 'center' : 'start'"
        no-animation
        :class="[classesDoTamanho, aparenciaDoBotao.classe]"
        @click="alternarGuia"
      >
        <template #icon>
          <Icon
            icon="i-lucide-circle-help"
            class="flex-shrink-0"
            :class="{ 'size-5': menuNovo }"
          />
        </template>
      </Button>
      <!-- Recolhido no menu novo, o botão vai quase até a borda: a bolinha entra um pouco para não sair da barra. -->
      <GuideDot
        v-if="avisosNovos > 0 || mostrarPonto"
        :numero="avisosNovos"
        :class="{ 'ltr:!-right-0.5 rtl:!-left-0.5': menuNovo && isCollapsed }"
      />
    </div>
    <TeleportWithDirection>
      <div
        v-if="mostrarIntro"
        ref="balaoRef"
        data-guia-intro
        role="dialog"
        aria-modal="false"
        :aria-label="$t('AUTONOMIA_GUIDE.LAUNCHER')"
        :style="posicaoDoBalao"
        class="fixed z-50 w-72 p-3 pb-2 rounded-xl bg-n-solid-2 outline outline-1 outline-n-container shadow-lg text-sm leading-6 text-n-slate-12 max-md:hidden"
        :class="{ invisible: !lugarDoBalaoVazio }"
      >
        <span
          aria-hidden="true"
          class="absolute bottom-4 ltr:-left-1.5 rtl:-right-1.5 size-3 rotate-45 bg-n-solid-2 ltr:border-l ltr:border-b rtl:border-r rtl:border-t border-n-container"
        />
        <p class="mb-1">{{ $t('AUTONOMIA_GUIDE.INTRO.TEXT') }}</p>
        <div class="flex items-center gap-2">
          <Button
            data-guia-entendi
            :label="$t('AUTONOMIA_GUIDE.INTRO.OK')"
            color="blue"
            sm
            class="!h-11"
            @click="entendi"
          />
          <Button
            data-guia-depois
            :label="$t('AUTONOMIA_GUIDE.INTRO.LATER')"
            color="slate"
            variant="ghost"
            sm
            class="!h-11"
            @click="depois"
          />
        </div>
      </div>
    </TeleportWithDirection>
  </div>
  <template v-else />
</template>
