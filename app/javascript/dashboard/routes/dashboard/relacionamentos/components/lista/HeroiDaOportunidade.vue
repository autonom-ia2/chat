<script setup>
import { computed, nextTick, onMounted, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import HeroiEscuro from '../comum/HeroiEscuro.vue';
import {
  BOTAO_DISCRETO_DO_HEROI as DISCRETO,
  BOTAO_PRINCIPAL_DO_HEROI as PRINCIPAL,
} from '../../carteira/botoesDoHeroi';
import { useIdioma } from '../../ficha/idioma';
import {
  apoioSemCampanha,
  fraseDaOportunidade,
} from '../../fonte/gruposDeOportunidade';
import { ACOES_DA_OPORTUNIDADE as ACOES } from '../../lista/useAcoesDaOportunidade';

// #4144 — o herói da lista enquanto uma oportunidade está escolhida: quantas
// pessoas são e os dois jeitos de falar com o grupo inteiro. Quem não pode
// criar campanha tem "Criar cards" como principal; quem não pode nenhum dos
// dois lê o próximo passo (a ficha da pessoa). `ninguemRecebe`: o servidor disse
// que ninguém do grupo pode receber campanha; o botão dela sai e a frase diz o
// que fazer. Enquanto a lista chega, ou se ela falhou, a frase vem sem número e os botões
// esperam; enquanto um botão trabalha só ele fica, para a tela não pular quando
// o ícone de espera o alarga. A frase é o título da tela e recebe o foco quando ela abre.
const props = defineProps({
  oportunidade: { type: Object, required: true },
  pessoas: { type: Number, default: 0 },
  carregando: { type: Boolean, default: false },
  podeCampanha: { type: Boolean, default: false },
  podeCards: { type: Boolean, default: false },
  ninguemRecebe: { type: Boolean, default: false },
  fazendo: { type: String, default: '' },
});
const emit = defineEmits(['campanha', 'cards']);

const { t } = useI18n();
const idioma = useIdioma();
const ta = chave => t(`RELACIONAMENTOS_OPORTUNIDADES.ACOES.${chave}`);

const frase = computed(() =>
  props.carregando || !props.pessoas
    ? t(props.oportunidade.nome)
    : fraseDaOportunidade({
        t,
        idioma: idioma.value,
        oportunidade: props.oportunidade,
        pessoas: props.pessoas,
      })
);
const comCampanha = computed(() => props.podeCampanha && !props.ninguemRecebe);
const temGente = computed(() => props.carregando || props.pessoas > 0);
const temAcao = computed(
  () => temGente.value && (comCampanha.value || props.podeCards)
);
const apoio = computed(() => {
  if (!temGente.value) return '';
  if (props.ninguemRecebe && props.podeCampanha) {
    return t(apoioSemCampanha(props.podeCards));
  }
  return temAcao.value ? '' : ta('SO_VER');
});
const parado = computed(() => props.carregando || Boolean(props.fazendo));

const heroi = useTemplateRef('heroi');
const focarNaFrase = () =>
  heroi.value?.$el
    .querySelector('[data-titulo-da-tela]')
    ?.focus({ preventScroll: true });
onMounted(focarNaFrase);
// O botão que tinha o foco saiu da tela: sem isto o foco cairia no nada.
watch(
  () => props.ninguemRecebe,
  async ligou => {
    if (!ligou) return;
    await nextTick();
    focarNaFrase();
  }
);
</script>

<template>
  <HeroiEscuro ref="heroi" titulo data-carteira="heroi-da-oportunidade">
    <template #frase>{{ frase }}</template>
    <template v-if="apoio" #apoio>{{ apoio }}</template>
    <template v-if="temAcao" #acao>
      <Button
        v-if="comCampanha && fazendo !== ACOES.CARDS"
        size="lg"
        :class="PRINCIPAL"
        data-carteira="criar-campanha"
        :disabled="parado"
        :is-loading="fazendo === ACOES.CAMPANHA"
        :label="ta('CRIAR_CAMPANHA')"
        @click="emit('campanha')"
      />
      <Button
        v-if="podeCards && fazendo !== ACOES.CAMPANHA"
        size="lg"
        :class="comCampanha ? DISCRETO : PRINCIPAL"
        data-carteira="criar-cards-do-grupo"
        :disabled="parado"
        :is-loading="fazendo === ACOES.CARDS"
        :label="ta('CRIAR_CARDS')"
        @click="emit('cards')"
      />
    </template>
  </HeroiEscuro>
</template>
