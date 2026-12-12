<script setup>
// Música de espera da caixa (#3512), na aba Ligações. A parte visual; quem fala com o servidor é a página.
// Já vem uma música pronta: trocar é opção de quem administra a caixa, e o atendente nunca vê esta tela.
// situacao: 'padrao' | 'propria' | 'pronta' (própria, acabou de ficar pronta) | 'preparando' |
// 'erro_formato' | 'erro_longa' | 'erro_envio'.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { useSoPodeVerOCanal } from '../../canal/partes/depois24/soPodeVerOCanal';

const props = defineProps({
  situacao: { type: String, default: 'padrao' },
  // A música salva na caixa é a própria (não muda enquanto uma nova é preparada ou falha no envio).
  propria: { type: Boolean, default: false },
  nomeDoArquivo: { type: String, default: '' },
  duracao: { type: String, default: '' },
  tocando: { type: Boolean, default: false },
  // A padrão mora no motor e o painel não tem o arquivo dela: só a própria dá para ouvir aqui.
  podeOuvir: { type: Boolean, default: true },
  // #3669: na tela nova do canal, uma seção dentro do "Ajustar ligações" do cartão.
  telaNova: { type: Boolean, default: false },
});

const emit = defineEmits(['ouvir', 'trocar', 'voltarParaPadrao']);

const { t } = useI18n();
const tx = (chave, valores) => t(`LIGACAO_NO_PAINEL.CAIXA.${chave}`, valores);
// Quem só pode ver não lê "trocar é opcional".
const soPodeVer = useSoPodeVerOCanal();

// Voltar para a padrão apaga a música enviada: pede confirmação antes.
const confirmandoPadrao = ref(false);
const preparando = computed(() => props.situacao === 'preparando');
const erro = computed(
  () =>
    ({
      erro_formato: 'MUSICA_ERRO_FORMATO',
      erro_longa: 'MUSICA_ERRO_LONGA',
      erro_envio: 'MUSICA_ERRO_ENVIO',
    })[props.situacao]
);

const arquivo = ref(null);
const escolher = () => arquivo.value?.click();
const escolheu = evento => {
  const [primeiro] = evento.target.files || [];
  if (primeiro) emit('trocar', primeiro);
  evento.target.value = '';
};
</script>

<template>
  <div
    class="flex flex-col"
    :class="telaNova ? 'gap-4 py-5 first:pt-4 last:pb-1' : 'gap-3 max-w-2xl'"
  >
    <div class="flex flex-col gap-1">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ tx('MUSICA_TITULO') }}
      </h3>
      <p class="mb-0 text-sm text-n-slate-11">
        {{ tx('MUSICA_TEXTO') }}
        <template v-if="!soPodeVer">{{ tx('MUSICA_TEXTO_MUDAR') }}</template>
      </p>
    </div>

    <div
      class="flex flex-col gap-4"
      :class="
        telaNova
          ? ''
          : 'p-5 rounded-2xl bg-n-solid-1 outline outline-1 outline-n-weak'
      "
    >
      <div class="flex items-center gap-4 min-w-0">
        <span
          class="grid place-content-center size-12 shrink-0 rounded-xl bg-n-teal-3 text-n-teal-11"
        >
          <Icon icon="i-ph-music-notes-bold" class="size-6" />
        </span>
        <div class="flex-1 min-w-0 flex flex-col gap-0.5">
          <span class="text-base font-medium text-n-slate-12 truncate">
            {{ propria ? nomeDoArquivo : tx('MUSICA_PADRAO') }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{
              propria
                ? tx('MUSICA_PROPRIA_DETALHE', { duracao })
                : tx('MUSICA_PADRAO_DETALHE')
            }}
          </span>
        </div>
        <NextButton
          v-if="podeOuvir"
          :label="tocando ? tx('MUSICA_PARAR') : tx('MUSICA_OUVIR')"
          :icon="tocando ? 'i-ph-stop-bold' : 'i-ph-play-bold'"
          slate
          faded
          class="!h-11 shrink-0"
          :aria-pressed="tocando"
          @click="emit('ouvir')"
        />
      </div>

      <div
        v-if="situacao === 'pronta'"
        class="flex items-start gap-2 pt-4 border-t border-n-weak text-sm text-n-teal-11"
        role="status"
        aria-live="polite"
      >
        <Icon icon="i-ph-check-circle-fill" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('MUSICA_PRONTA') }}</span>
      </div>

      <div
        v-if="confirmandoPadrao"
        class="flex flex-col gap-3 p-3 rounded-xl bg-n-amber-2 outline outline-1 outline-n-amber-6"
        role="alertdialog"
      >
        <span class="text-sm text-n-slate-12">
          {{ tx('MUSICA_CONFIRMAR_PADRAO') }}
        </span>
        <div class="flex flex-wrap gap-2">
          <NextButton
            :label="tx('MUSICA_SIM_PADRAO')"
            amber
            class="!h-11"
            @click="
              confirmandoPadrao = false;
              emit('voltarParaPadrao');
            "
          />
          <NextButton
            :label="t('LIGACAO_NO_PAINEL.CARTAO.VOLTAR')"
            slate
            faded
            class="!h-11"
            @click="confirmandoPadrao = false"
          />
        </div>
      </div>

      <div
        v-else-if="preparando"
        class="flex items-start gap-2 pt-4 border-t border-n-weak text-sm text-n-slate-12"
        role="status"
        aria-live="polite"
      >
        <Spinner class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('MUSICA_PREPARANDO') }}</span>
      </div>

      <div
        v-else-if="erro"
        class="flex items-start gap-3 p-3 rounded-xl bg-n-amber-2 outline outline-1 outline-n-amber-6 text-sm"
        role="alert"
      >
        <Icon
          icon="i-ph-warning-circle-bold"
          class="size-5 shrink-0 mt-0.5 text-n-amber-11"
        />
        <div class="flex-1 flex flex-col gap-1">
          <span class="font-medium text-n-slate-12">{{ tx(erro) }}</span>
          <span class="text-n-slate-11">{{ tx('MUSICA_CONTINUA') }}</span>
        </div>
      </div>

      <div
        v-if="!preparando && !confirmandoPadrao"
        class="flex flex-wrap items-center gap-2 pt-4 border-t border-n-weak"
      >
        <NextButton
          :label="erro ? tx('MUSICA_ESCOLHER_OUTRA') : tx('MUSICA_TROCAR')"
          icon="i-ph-upload-simple-bold"
          blue
          :variant="erro ? 'solid' : 'faded'"
          class="!h-11"
          @click="escolher"
        />
        <NextButton
          v-if="propria"
          :label="tx('MUSICA_VOLTAR_PADRAO')"
          slate
          ghost
          class="!h-11"
          @click="confirmandoPadrao = true"
        />
        <span class="basis-full text-sm text-n-slate-11">
          {{ tx('MUSICA_FORMATOS') }}
        </span>
        <input
          ref="arquivo"
          type="file"
          accept="audio/mpeg,audio/wav,audio/ogg,audio/mp4,.mp3,.wav,.ogg,.m4a"
          class="hidden"
          @change="escolheu"
        />
      </div>
    </div>
  </div>
</template>
