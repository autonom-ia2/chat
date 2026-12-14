<script setup>
import { computed, onBeforeUnmount, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import { usePopoverState } from '../provider';
import SidebarCollapsedPopover from '../SidebarCollapsedPopover.vue';
import { folhasDe } from '../forkSidebarMenu';
import ForkDica from './ForkDica.vue';
import SinalDoWhatsapp from './SinalDoWhatsapp.vue';
import { useWhatsappCaido } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';
// #1809: pastas da caixa de e-mail (Escrever, Entrada, Spam, Lixeira) também no balão.
import { comPastasNoBalao } from 'dashboard/components-next/conversa-canal/email/pastasDoEmailNoMenu';
import { useCaixaDeEmailNova } from 'dashboard/components-next/conversa-canal/email/caixaDeEmailNova';
import EscreverDoEmail from 'dashboard/components-next/conversa-canal/email/EscreverDoEmail.vue';

// Menu novo recolhido (#1617): só o ícone. Item com filhos abre o mesmo balão do menu de sempre ao passar o
// mouse ou focar pelo teclado; o clique leva à primeira tela dele.
const props = defineProps({
  item: { type: Object, required: true },
  ativa: { type: Object, default: null },
  tema: { type: Object, required: true },
  contagem: { type: Number, default: 0 },
  pendencia: { type: String, default: '' },
  // #3719 PR 4: a pílula do item Cotação ({ texto, tom }); recolhido, vira o ponto na cor dela e o texto no nome.
  pilula: { type: Object, default: null },
});

const {
  activePopover,
  setActivePopover,
  closeActivePopover,
  scheduleClose,
  cancelClose,
} = usePopoverState();

const { t } = useI18n();
const ehEmailNova = useCaixaDeEmailNova();
const filhosDoBalao = computed(
  () => comPastasNoBalao(props.item, ehEmailNova).children
);

// #3326: o WhatsApp de uma caixa caiu. O sinal fica no ícone de Conversas.
const { temCaixaFora, rotulos } = useWhatsappCaido();
const whatsappFora = computed(() => {
  if (props.item.name !== 'Conversation' || !temCaixaFora.value) return '';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(rotulos.value.menu);
});

// O ponto do ícone é só visual: a contagem, a pendência ou o WhatsApp fora vão no nome do link para o leitor de tela.
const corDoPonto = computed(() => {
  if (props.pilula) {
    return props.pilula.tom === 'ambar' ? 'bg-n-amber-9' : 'bg-n-teal-9';
  }
  if (props.pendencia) return 'bg-n-amber-9';
  return props.contagem > 0 ? 'bg-n-blue-9' : '';
});
const nomeAcessivel = computed(() => {
  let noPonto = props.pilula?.texto || props.pendencia;
  if (!noPonto && props.contagem > 0) {
    noPonto = t(
      'FORK_SIDEBAR.NOVAS',
      { count: props.contagem },
      props.contagem
    );
  }
  const extra = [whatsappFora.value, noPonto].filter(Boolean).join('. ');
  return extra
    ? t('FORK_SIDEBAR.ROTULO_COM_EXTRA', { item: props.item.label, extra })
    : props.item.label;
});

const temFilhos = computed(() => Boolean(props.item.children?.length));
const destino = computed(() => props.item.to || folhasDe(props.item)[0]?.to);
const marcado = computed(() => props.ativa?.item.name === props.item.name);
const balaoAberto = computed(
  () => temFilhos.value && activePopover.value === props.item.name
);

const gatilho = ref(null);
const retangulo = ref({ top: 0, left: 0, bottom: 0, right: 0 });
const ordenando = ref(false);

const medir = () => {
  // O RouterLink devolve o componente; a medida é do <a> dele.
  const caixa = gatilho.value?.$el?.getBoundingClientRect();
  if (caixa) {
    retangulo.value = {
      top: caixa.top,
      left: caixa.left,
      bottom: caixa.bottom,
      right: caixa.right,
    };
  }
};

// Item sem filhos: dica com o nome depois de ~300 ms (mouse ou foco); some ao sair, ao perder o foco e no Esc.
const ESPERA_DA_DICA = 300;
const idDaDica = `fork-dica-${useId()}`;
const dicaVisivel = ref(false);
let relogio = null;
const mostrarDica = () => {
  clearTimeout(relogio);
  relogio = setTimeout(() => {
    medir();
    dicaVisivel.value = true;
  }, ESPERA_DA_DICA);
};
const esconderDica = () => {
  clearTimeout(relogio);
  dicaVisivel.value = false;
};
onBeforeUnmount(() => clearTimeout(relogio));

const abrir = () => {
  if (!temFilhos.value) {
    mostrarDica();
    return;
  }
  cancelClose();
  medir();
  setActivePopover(props.item.name);
};

const sair = () => {
  if (!temFilhos.value) {
    esconderDica();
    return;
  }
  if (ordenando.value) return;
  scheduleClose(200);
};

const fechar = () => {
  if (activePopover.value === props.item.name) closeActivePopover();
};

const aoOrdenar = aberto => {
  ordenando.value = aberto;
  cancelClose();
};
</script>

<template>
  <li class="relative" @mouseenter="abrir" @mouseleave="sair">
    <RouterLink
      ref="gatilho"
      :to="destino"
      :data-menu-item="item.name"
      :aria-label="nomeAcessivel"
      :aria-describedby="temFilhos ? undefined : idDaDica"
      :aria-current="marcado ? 'page' : undefined"
      class="relative grid transition-colors duration-150 size-11 place-items-center rounded-xl motion-reduce:transition-none"
      :class="[tema.foco, marcado ? tema.ativo : [tema.icone, tema.passar]]"
      @focus="abrir"
      @blur="esconderDica"
      @keydown.esc="esconderDica"
    >
      <Icon :icon="item.icon" class="size-5" aria-hidden="true" />
      <SinalDoWhatsapp v-if="whatsappFora" ponto />
      <span
        v-if="corDoPonto"
        aria-hidden="true"
        class="absolute rounded-full top-2 end-2 ring-2 ring-n-background"
        :class="[corDoPonto, pilula ? 'size-3' : 'size-2.5']"
      />
    </RouterLink>
    <ForkDica
      v-if="!temFilhos"
      :id="idDaDica"
      :texto="nomeAcessivel"
      :visivel="dicaVisivel"
      :retangulo="retangulo"
    />
    <SidebarCollapsedPopover
      v-if="balaoAberto"
      :label="item.label"
      :children="filhosDoBalao"
      :active-child="marcado ? ativa.folha || undefined : undefined"
      :trigger-rect="retangulo"
      @close="fechar"
      @mouseenter="cancelClose"
      @mouseleave="sair"
      @sort-toggle="aoOrdenar"
    />
    <!-- Uma gaveta só, no ícone de Conversas (onde ficam as caixas). -->
    <EscreverDoEmail v-if="item.name === 'Conversation'" />
  </li>
</template>
