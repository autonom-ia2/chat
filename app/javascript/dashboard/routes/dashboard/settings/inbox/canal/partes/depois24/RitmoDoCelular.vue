<script setup>
// #3669 (tela 21) — quantas mensagens o celular manda por minuto, no máximo (1 a 120, como o servidor aceita). Muda na hora,
// um pouco depois do último toque, com Desfazer. O esboço propõe uma chave "Espaçar as mensagens": depende de o servidor
// aceitar envio sem teto (#3691); até lá, o número.
import { computed, ref, watch, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import SecaoDoAjuste from './SecaoDoAjuste.vue';
import SituacaoDoSalvar from './SituacaoDoSalvar.vue';
import { useSoPodeVerOCanal } from './soPodeVerOCanal';
import { useSalvarComDesfazer } from './useSalvarComDesfazer';
import {
  PACE_MIN,
  PACE_MAX,
  PACE_RECOMMENDED,
} from '../../../settingsPage/whatsappHybridState';

const props = defineProps({
  ritmo: { type: Number, default: PACE_RECOMMENDED },
  ritmoCampanha: { type: Number, default: 0 },
  salvar: { type: Function, required: true },
});

const ESPERA_MS = 800;
const { t } = useI18n();
const valor = ref(props.ritmo || PACE_RECOMMENDED);
const salvo = ref(valor.value);
// O ritmo raramente muda: à vista, o valor numa frase; o controle abre em Mudar.
const mudando = ref(false);
// Quem só pode ver lê o ritmo na frase; o "Mudar" e o "muda na hora" não aparecem.
const soPodeVer = useSoPodeVerOCanal();
const { situacao, anterior, mudar, tentar, desfazer } = useSalvarComDesfazer(
  async novo => {
    const ok = await props.salvar({ rate_limit_per_minute: novo });
    if (ok) salvo.value = novo;
    return ok;
  }
);

watch(
  () => props.ritmo,
  novo => {
    if (novo && !['salvando', 'erro'].includes(situacao.value)) {
      valor.value = novo;
      salvo.value = novo;
    }
  }
);

let espera = null;
const agendar = () => {
  clearTimeout(espera);
  espera = setTimeout(() => {
    if (valor.value !== salvo.value) mudar(valor.value, salvo.value);
  }, ESPERA_MS);
};
// Quem sai da parte antes da espera não perde o número escolhido: ele vai na hora.
onBeforeUnmount(() => {
  clearTimeout(espera);
  if (valor.value !== salvo.value) mudar(valor.value, salvo.value);
});

const limitar = numero =>
  Math.min(Math.max(Math.round(numero), PACE_MIN), PACE_MAX);
const passo = delta => {
  valor.value = limitar(valor.value + delta);
  agendar();
};
const texto = ref(String(valor.value));
watch(valor, novo => {
  texto.value = String(novo);
});
const aoDigitar = evento => {
  const digitos = [...evento.target.value].filter(c => c >= '0' && c <= '9');
  texto.value = digitos.join('');
  const numero = Number(texto.value);
  // Fora de 1 a 120 o campo espera a pessoa terminar de digitar; ao sair, fica o mais perto que vale.
  if (!texto.value || numero !== limitar(numero)) return;
  valor.value = numero;
  agendar();
};
const aoSair = () => {
  if (texto.value && limitar(Number(texto.value)) !== valor.value) {
    valor.value = limitar(Number(texto.value));
    agendar();
  }
  texto.value = String(valor.value);
};

const voltar = () => {
  clearTimeout(espera);
  valor.value = anterior.value;
  desfazer();
};

const campanha = computed(() =>
  props.ritmoCampanha
    ? t('CANAL_24H.RITMO.CAMPANHA', { n: props.ritmoCampanha })
    : ''
);
</script>

<template>
  <SecaoDoAjuste
    data-ritmo
    :titulo="t('CANAL_24H.RITMO.TITULO')"
    :apoio="
      soPodeVer
        ? t('CANAL_24H.RITMO.APOIO')
        : `${t('CANAL_24H.RITMO.APOIO')} ${t('CANAL_24H.RITMO.APOIO_MUDAR')}`
    "
  >
    <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
      <span data-ritmo-resumo class="text-base text-n-slate-12">
        {{ t('CANAL_24H.RITMO.RESUMO', { n: salvo }) }}
      </span>
      <button
        v-if="!soPodeVer"
        type="button"
        data-mudar-ritmo
        class="px-0 text-sm font-semibold min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        :aria-expanded="mudando"
        aria-controls="d24-ritmo-controle"
        @click="mudando = !mudando"
      >
        {{ mudando ? t('CANAL_24H.RITMO.FECHAR') : t('CANAL_24H.RITMO.MUDAR') }}
      </button>
    </div>
    <div v-show="mudando" id="d24-ritmo-controle" class="flex flex-col gap-4">
      <div class="flex flex-wrap items-center gap-3">
        <div
          class="inline-flex items-center overflow-hidden rounded-xl ring-1 ring-inset ring-n-slate-7"
        >
          <button
            data-menos
            type="button"
            class="grid min-h-11 min-w-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            :aria-label="t('CANAL_24H.RITMO.MENOS')"
            :disabled="valor <= PACE_MIN"
            @click="passo(-1)"
          >
            <span class="i-lucide-minus size-4" aria-hidden="true" />
          </button>
          <input
            data-ritmo-valor
            :value="texto"
            type="text"
            inputmode="numeric"
            :aria-label="t('CANAL_24H.RITMO.QUANTAS')"
            class="!w-16 text-lg font-semibold text-center !border-0 !mb-0 !h-11 !rounded-none !shadow-none !px-0 !py-0 min-h-11 !bg-transparent text-n-slate-12 focus:outline-none focus:ring-2 focus:ring-inset focus:ring-n-blue-8"
            @input="aoDigitar"
            @blur="aoSair"
          />
          <button
            data-mais
            type="button"
            class="grid min-h-11 min-w-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            :aria-label="t('CANAL_24H.RITMO.MAIS')"
            :disabled="valor >= PACE_MAX"
            @click="passo(1)"
          >
            <span class="i-lucide-plus size-4" aria-hidden="true" />
          </button>
        </div>
        <span class="text-base text-n-slate-12">
          {{ t('CANAL_24H.RITMO.POR_MINUTO') }}
        </span>
      </div>
      <p class="m-0 text-sm text-n-slate-11">
        {{ t('CANAL_24H.RITMO.TEXTO') }}
      </p>
      <p v-if="campanha" class="m-0 text-sm text-n-slate-11">{{ campanha }}</p>
    </div>
    <SituacaoDoSalvar
      :class="situacao ? '' : '-mt-4'"
      :situacao="situacao"
      :pode-desfazer="Number.isInteger(anterior)"
      @desfazer="voltar"
      @tentar="tentar"
    />
  </SecaoDoAjuste>
</template>
