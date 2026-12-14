<script setup>
// #3669 (tela 48) — desconectar tira o celular de Aparelhos conectados e exige QR Code para voltar. Confirma antes, com o
// que muda e o caminho de só pausar (desligar a chave lá em cima).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  ocupado: { type: Boolean, default: false },
  // Ainda ligado: oferece "Só pausar".
  podePausar: { type: Boolean, default: false },
  // As ligações tocam no painel por este celular: desconectar também as para.
  comLigacoes: { type: Boolean, default: false },
});
const emit = defineEmits(['desconectar', 'pausar']);

const { t } = useI18n();
const dialogo = ref(null);
// #3897 — primeiro o que se perde, a garantia por último, cada um com o seu ícone.
// O ícone fica escondido do leitor de tela; quem ouve recebe "Muda:" ou "Continua:" antes do texto.
const PERDA = {
  icone: 'i-lucide-circle-minus text-n-ruby-11',
  rotulo: 'CANAL_24H.DESCONECTAR.SR_PERDA',
};
const GARANTIA = {
  icone: 'i-lucide-circle-check text-n-teal-11',
  rotulo: 'CANAL_24H.DESCONECTAR.SR_GARANTIA',
};
const ITENS = computed(() => [
  { chave: 'ITEM_1', ...PERDA },
  ...(props.comLigacoes ? [{ chave: 'ITEM_LIGACOES', ...PERDA }] : []),
  { chave: 'ITEM_4', ...PERDA },
  { chave: 'ITEM_3', ...GARANTIA },
]);

const confirmar = () => {
  emit('desconectar');
  dialogo.value?.close();
};
const pausar = () => {
  emit('pausar');
  dialogo.value?.close();
};
</script>

<template>
  <section
    data-desconectar
    class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-ruby-6 sm:flex-row sm:items-center sm:justify-between sm:p-6"
  >
    <div class="flex flex-col gap-1">
      <h3 class="m-0 text-lg font-semibold text-n-slate-12">
        {{ t('CANAL_24H.DESCONECTAR.TITULO') }}
      </h3>
      <p v-if="podePausar" class="m-0 text-sm text-n-slate-11">
        {{ t('CANAL_24H.DESCONECTAR.APOIO') }}
      </p>
    </div>
    <Button
      data-abrir-desconectar
      color="ruby"
      variant="outline"
      class="min-h-11 shrink-0"
      :is-loading="ocupado"
      :label="t('CANAL_24H.DESCONECTAR.BOTAO')"
      @click="dialogo?.open()"
    />
    <Dialog
      ref="dialogo"
      type="alert"
      :title="t('CANAL_24H.DESCONECTAR.PERGUNTA')"
      :confirm-button-label="t('CANAL_24H.DESCONECTAR.CONFIRMAR')"
      :cancel-button-label="t('CANAL_24H.DESCONECTAR.CANCELAR')"
      @confirm="confirmar"
    >
      <ul class="flex flex-col gap-2 p-0 m-0 list-none">
        <li
          v-for="item in ITENS"
          :key="item.chave"
          :data-item="item.chave"
          class="flex items-start gap-2 text-sm text-n-slate-11"
        >
          <span
            class="size-4 mt-0.5 shrink-0"
            :class="item.icone"
            aria-hidden="true"
          />
          <span>
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            <span class="sr-only">{{ t(item.rotulo) }}</span>
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            {{ t(`CANAL_24H.DESCONECTAR.${item.chave}`) }}
          </span>
        </li>
      </ul>
      <div
        v-if="podePausar"
        class="flex flex-col gap-2 p-4 rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:flex-row sm:items-center sm:justify-between"
      >
        <span class="flex flex-col gap-0.5">
          <span class="text-sm font-semibold text-n-slate-12">
            {{ t('CANAL_24H.DESCONECTAR.PAUSAR_TITULO') }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{
              comLigacoes
                ? t('CANAL_24H.DESCONECTAR.PAUSAR_TEXTO_COM_LIGACOES')
                : t('CANAL_24H.DESCONECTAR.PAUSAR_TEXTO')
            }}
          </span>
        </span>
        <Button
          data-so-pausar
          type="button"
          color="slate"
          variant="faded"
          class="min-h-11 shrink-0"
          :label="t('CANAL_24H.DESCONECTAR.PAUSAR')"
          @click="pausar"
        />
      </div>
    </Dialog>
  </section>
</template>
