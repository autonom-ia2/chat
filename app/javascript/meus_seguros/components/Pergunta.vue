<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import ActionButton from '../../public_booking_v2/components/ActionButton.vue';
import { comBarras, paraIso, soDigitos } from '../helpers/datas';

// O único passo da página: a pessoa diz um dado que só ela sabe, e o aparelho dela fica lembrado.
const props = defineProps({
  tipo: { type: String, required: true },
  outra: { type: String, default: '' },
  errou: { type: Boolean, default: false },
  enviando: { type: Boolean, default: false },
  falar: { type: String, default: '' },
});
const emit = defineEmits(['responder', 'trocar']);

const { t } = useI18n();
const tp = chave => t(`MEUS_SEGUROS.PERGUNTA.${chave}`);
const TAMANHO = { nascimento: 8, cpf: 4, cnpj: 4, placa: 7 };
// A placa e o CNPJ podem ter letras.
const COM_LETRAS = ['placa', 'cnpj'];

const texto = ref('');
const falta = ref(false);
const mexeu = ref(false);
const campo = ref(null);
const chave = computed(() => props.tipo.toUpperCase());

const limpo = computed(() =>
  COM_LETRAS.includes(props.tipo)
    ? [...texto.value.toUpperCase()]
        .filter(l => (l >= 'A' && l <= 'Z') || (l >= '0' && l <= '9'))
        .join('')
    : soDigitos(texto.value)
);
const resposta = computed(() => {
  if (props.tipo === 'nascimento') return paraIso(limpo.value);
  return limpo.value.length === TAMANHO[props.tipo] ? limpo.value : null;
});
const recado = computed(() => {
  if (falta.value) {
    const inteiro = limpo.value.length === TAMANHO[props.tipo];
    if (inteiro) return tp(`ERRO_${chave.value}`);
    return tp(props.tipo === 'nascimento' ? 'FALTA_NASCIMENTO' : 'FALTA');
  }
  return props.errou && !mexeu.value ? tp(`ERRO_${chave.value}`) : '';
});

const responder = () => {
  if (props.enviando) return;
  if (resposta.value) {
    emit('responder', { tipo: props.tipo, valor: resposta.value });
    return;
  }
  falta.value = true;
  campo.value?.focus();
};
// Completou o dado: abre sozinho. O botão fica para quem procura por ele.
const digitar = evento => {
  const antes = limpo.value;
  falta.value = false;
  mexeu.value = true;
  texto.value = evento.target.value;
  const cortado = limpo.value.slice(0, TAMANHO[props.tipo]);
  texto.value = props.tipo === 'nascimento' ? comBarras(cortado) : cortado;
  evento.target.value = texto.value;
  if (cortado !== antes && cortado.length === TAMANHO[props.tipo]) responder();
};

watch(
  () => [props.enviando, props.tipo],
  ([enviando, tipo], [, tipoDeAntes]) => {
    if (enviando) return;
    if (tipo !== tipoDeAntes) texto.value = '';
    // Não bateu: o que ela escreveu fica, já marcado, para conferir ou trocar.
    mexeu.value = false;
    nextTick(() => campo.value?.select());
  }
);
onMounted(() => campo.value?.focus());
</script>

<template>
  <form
    data-pergunta
    class="flex flex-col gap-6 rounded-2xl border border-solid border-bk-line bg-bk-card p-4 shadow-sm md:p-6"
    novalidate
    @submit.prevent="responder"
  >
    <div class="flex flex-col gap-2">
      <label
        for="resposta"
        class="text-balance text-2xl font-bold leading-tight text-bk-strong"
      >
        {{ tp(chave) }}
      </label>
      <p id="para-que" class="m-0 text-base text-bk-medium">
        {{ tp('PARA_QUE') }}
      </p>
    </div>
    <div class="flex flex-col gap-1">
      <input
        id="resposta"
        ref="campo"
        :value="texto"
        :inputmode="COM_LETRAS.includes(tipo) ? 'text' : 'numeric'"
        :placeholder="tp(`${chave}_EXEMPLO`)"
        :aria-invalid="Boolean(recado)"
        aria-describedby="para-que recado"
        autocomplete="off"
        autocapitalize="characters"
        class="m-0 h-16 w-full rounded-xl border-2 border-solid bg-bk-field px-4 text-center text-2xl font-semibold tabular-nums tracking-wide text-bk-strong placeholder:font-normal placeholder:text-bk-soft focus:outline-none"
        :class="
          recado
            ? 'border-bk-danger-text'
            : 'border-bk-line-field focus:border-[var(--brand)]'
        "
        @input="digitar"
      />
      <p
        id="recado"
        role="alert"
        class="m-0 text-base font-medium text-bk-danger-text empty:hidden"
      >
        {{ recado }}
      </p>
    </div>
    <div class="flex flex-col gap-3">
      <ActionButton type="submit" :disabled="enviando">
        {{ enviando ? t('MEUS_SEGUROS.ABRINDO') : tp('VER') }}
      </ActionButton>
      <template v-if="errou">
        <ActionButton
          v-if="outra"
          variant="secondary"
          class="!py-2.5"
          @click="emit('trocar')"
        >
          {{ tp(`OUTRA_${outra.toUpperCase()}`) }}
        </ActionButton>
        <ActionButton v-if="falar" :href="falar" variant="ghost" external>
          <span class="i-ri-whatsapp-line size-6" aria-hidden="true" />
          {{ t('MEUS_SEGUROS.FALAR') }}
        </ActionButton>
      </template>
    </div>
  </form>
</template>
