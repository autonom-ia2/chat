<script setup>
// #3930 — o que o servidor viu ao abrir a página do site, no lugar do "Ainda não vimos o chat": uma frase e um passo.
// Não achar o código nunca vira "falta o código": colocado pelo Google Tag Manager, ele não aparece para o servidor.
// Some quando o chat aparece no navegador de alguém, que vale mais (quem decide é a tela).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';

const props = defineProps({
  // 'conferindo', 'codigo_na_pagina', 'codigo_de_outro_canal', 'nao_achamos' ou 'nao_abriu'.
  estado: { type: String, required: true },
  site: { type: String, required: true },
  // A própria pessoa coloca o código: o passo é dela, e não de quem cuida do site.
  sozinho: { type: Boolean, default: false },
  porEmail: { type: Boolean, default: false },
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
          icone: props.porEmail ? 'i-lucide-mail' : 'i-ri-whatsapp-line',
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
          icone: 'i-ri-whatsapp-line',
          rotulo: 'NAO_APARECEU.PERGUNTAR',
          acao: () => emit('perguntar'),
        },
  },
  nao_abriu: {
    chave: 'NAO_ABRIU',
    tom: 'ambar',
    passo: {
      icone: 'i-lucide-pencil',
      rotulo: 'CONFERENCIA.NAO_ABRIU.CONFERIR',
      acao: () => emit('conferirEndereco'),
    },
  },
}));
const vista = computed(() => VISTAS.value[props.estado]);
// Só estes dois mudam com quem coloca o código.
const texto = computed(() =>
  props.sozinho && ['DE_OUTRO_CANAL', 'NAO_ACHAMOS'].includes(vista.value.chave)
    ? 'TEXTO_EU'
    : 'TEXTO'
);
</script>

<template>
  <AvisoDaJornada
    data-diagnostico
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
    </template>
  </AvisoDaJornada>
</template>
