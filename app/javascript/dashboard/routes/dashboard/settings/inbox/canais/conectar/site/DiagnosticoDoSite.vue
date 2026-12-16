<script setup>
// #3930 — o que o servidor viu ao abrir a página do site, no lugar do "Ainda não vimos o chat": uma frase, um passo e, quando
// há outra saída, um link ao lado.
// Não achar o código nunca vira "falta o código": colocado pelo Google Tag Manager, ele não aparece para o servidor.
// Some quando o chat aparece no navegador de alguém, que vale mais (quem decide é a tela).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';

const props = defineProps({
  // 'conferindo', 'codigo_na_pagina', 'codigo_de_outro_canal', 'nao_achamos' ou 'nao_abriu'.
  estado: { type: String, required: true },
  site: { type: String, required: true },
  // A própria pessoa coloca o código: o passo é dela, e não de quem cuida do site.
  sozinho: { type: Boolean, default: false },
  porEmail: { type: Boolean, default: false },
  // O código está na página, ela já abriu o site e o chat não apareceu: repetir "abra o site" seria andar em círculo.
  deNovo: { type: Boolean, default: false },
  inbox: { type: Object, default: null },
});

const emit = defineEmits([
  'abrirSite',
  'mandarCodigo',
  'copiarCodigo',
  'perguntar',
  'conferirEndereco',
]);

const { t } = useI18n();
const CODIGO = 'CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.CODIGO';
const tk = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`${CODIGO}.${chave}`, valores);

const copiou = ref(false);
const copiar = () => {
  copiou.value = true;
  emit('copiarCodigo');
};

const doEnvio = computed(() =>
  props.porEmail ? 'i-lucide-mail' : 'i-ri-whatsapp-line'
);
const abrir = {
  icone: 'i-lucide-external-link',
  rotulo: 'NAO_APARECEU.ABRIR_DE_NOVO',
  acao: () => emit('abrirSite'),
};
const VISTAS = computed(() => ({
  conferindo: { chave: 'CONFERINDO', tom: 'azul' },
  codigo_na_pagina: { chave: 'NA_PAGINA', tom: 'azul', passo: abrir },
  codigo_de_outro_canal: {
    chave: 'DE_OUTRO_CANAL',
    tom: 'ambar',
    passo: props.sozinho
      ? {
          icone: copiou.value ? 'i-lucide-check' : 'i-lucide-copy',
          rotulo: copiou.value
            ? 'CONFERENCIA.DE_OUTRO_CANAL.COPIADO'
            : 'CONFERENCIA.DE_OUTRO_CANAL.COPIAR',
          acao: copiar,
        }
      : {
          icone: doEnvio.value,
          rotulo: 'CONFERENCIA.DE_OUTRO_CANAL.MANDAR',
          acao: () => emit('mandarCodigo'),
        },
  },
  nao_achamos: {
    chave: 'NAO_ACHAMOS',
    tom: 'ambar',
    passo: props.sozinho
      ? abrir
      : {
          icone: doEnvio.value,
          rotulo: 'NAO_APARECEU.PERGUNTAR',
          acao: () => emit('perguntar'),
        },
    link: props.sozinho ? null : abrir,
  },
  nao_abriu: {
    chave: 'NAO_ABRIU',
    tom: 'ambar',
    passo: { ...abrir, rotulo: 'ESPERA.ABRIR_SITE' },
    link: {
      icone: 'i-lucide-pencil',
      rotulo: 'CONFERENCIA.NAO_ABRIU.CONFERIR',
      acao: () => emit('conferirEndereco'),
    },
  },
}));
const vista = computed(() => VISTAS.value[props.estado]);
const pedeAjuda = computed(
  () => props.deNovo && props.estado === 'codigo_na_pagina'
);
const texto = computed(() => {
  if (pedeAjuda.value) return 'TEXTO_DE_NOVO';
  // Só estes dois mudam com quem coloca o código.
  return props.sozinho &&
    ['DE_OUTRO_CANAL', 'NAO_ACHAMOS'].includes(vista.value.chave)
    ? 'TEXTO_EU'
    : 'TEXTO';
});
</script>

<template>
  <AvisoDaJornada
    data-diagnostico
    class="outline-none"
    :data-estado="estado"
    :tom="vista.tom"
    :girando="estado === 'conferindo'"
    icone="i-lucide-globe"
    :titulo="tk(`CONFERENCIA.${vista.chave}.TITULO`, { site })"
    :texto="tk(`CONFERENCIA.${vista.chave}.${texto}`)"
  >
    <template v-if="vista.passo" #acoes>
      <BotaoDaJornada
        data-passo-do-diagnostico
        :icone="vista.passo.icone"
        :rotulo="tk(vista.passo.rotulo)"
        @click="vista.passo.acao"
      />
      <button
        v-if="vista.link"
        type="button"
        data-link-do-diagnostico
        class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold underline rounded-lg sm:ms-1 sm:self-center min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="vista.link.acao"
      >
        <span class="size-4" :class="vista.link.icone" aria-hidden="true" />
        {{ tk(vista.link.rotulo) }}
      </button>
      <PedirAjudaAEquipe
        v-if="pedeAjuda"
        motivo="NAO_APARECEU"
        prefixo="CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.AJUDA"
        :caixa="inbox"
        :linhas="[
          t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.AJUDA.SITE', { site }),
        ]"
      />
    </template>
  </AvisoDaJornada>
</template>
