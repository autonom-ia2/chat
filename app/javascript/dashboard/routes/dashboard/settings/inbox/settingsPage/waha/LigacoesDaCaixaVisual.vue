<script setup>
// Aba "Ligações" da caixa WAHA (#3502): uma chave só. A parte visual; quem fala com o
// servidor é a página que a usa. situacao: 'desligado' | 'ligando' | 'ligado' | 'desligando' | 'erro' | 'erro_leitura'.
// Caixa que ainda não pode ligar (disponivel falso): diz por quê e quem resolve. Quem só vê a caixa: chave travada.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  situacao: { type: String, required: true },
  ligado: { type: Boolean, default: false },
  disponivel: { type: Boolean, default: true },
  motivo: { type: String, default: '' },
  podeMudar: { type: Boolean, default: true },
});

const emit = defineEmits(['alternar', 'tentarDeNovo']);

const TEXTO_DO_MOTIVO = {
  conta_sem_motor_proprio: 'MOTIVO_CONTA_SEM_MOTOR_PROPRIO',
  motor_sem_ligacoes: 'MOTIVO_MOTOR_SEM_LIGACOES',
};

const { t } = useI18n();
const tx = chave => t(`LIGACAO_NO_PAINEL.CAIXA.${chave}`);

const trabalhando = computed(() =>
  ['ligando', 'desligando'].includes(props.situacao)
);
const travada = computed(() => trabalhando.value || !props.podeMudar);
const textoDoMotivo = computed(() =>
  tx(TEXTO_DO_MOTIVO[props.motivo] || 'MOTIVO_MOTOR_SEM_LIGACOES')
);

const estado = computed(() => {
  switch (props.situacao) {
    case 'ligando':
      return { texto: tx('LIGANDO'), cor: 'text-n-slate-12', carregando: true };
    case 'desligando':
      return {
        texto: tx('DESLIGANDO'),
        cor: 'text-n-slate-12',
        carregando: true,
      };
    case 'ligado':
      return {
        texto: tx('LIGADO'),
        cor: 'text-n-teal-11',
        icone: 'i-ph-check-circle-fill',
      };
    case 'erro':
      return {
        texto: tx('ERRO'),
        cor: 'text-n-ruby-11',
        icone: 'i-ph-warning-circle-fill',
      };
    default:
      return {
        texto: tx('DESLIGADO'),
        cor: 'text-n-slate-11',
        icone: 'i-ph-device-mobile-bold',
      };
  }
});

const valor = computed({
  get: () => props.ligado,
  set: () => emit('alternar'),
});
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-lg font-semibold text-n-slate-12">
        {{ tx('TITULO') }}
      </h2>
      <p class="mb-0 text-sm text-n-slate-11">{{ tx('SUBTITULO') }}</p>
    </div>

    <div
      v-if="situacao === 'erro_leitura'"
      class="flex flex-col gap-4 p-5 rounded-2xl bg-n-solid-1 outline outline-1 outline-n-weak"
    >
      <div
        class="flex items-start gap-2 text-sm text-n-ruby-11"
        role="status"
        aria-live="polite"
      >
        <Icon icon="i-ph-warning-circle-fill" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('LEITURA_ERRO') }}</span>
      </div>
      <NextButton
        :label="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
        icon="i-ph-arrow-clockwise-bold"
        blue
        class="self-start !h-11"
        @click="emit('tentarDeNovo')"
      />
    </div>

    <div
      v-else-if="!disponivel"
      class="flex items-start gap-3 p-5 rounded-2xl bg-n-amber-2 outline outline-1 outline-n-amber-6"
      role="status"
    >
      <Icon
        icon="i-ph-clock-countdown-bold"
        class="size-5 shrink-0 mt-0.5 text-n-amber-11"
      />
      <div class="flex-1 flex flex-col gap-1 text-sm">
        <span class="text-base font-medium text-n-slate-12">
          {{ tx('PENDENTE_TITULO') }}
        </span>
        <span class="text-n-slate-11">{{ textoDoMotivo }}</span>
        <span class="text-n-slate-11">{{ tx('ENQUANTO_ISSO') }}</span>
      </div>
    </div>

    <div
      v-else
      class="flex flex-col gap-4 p-5 rounded-2xl bg-n-solid-1 outline outline-1 outline-n-weak"
    >
      <label
        class="flex items-start gap-4 min-h-11"
        :class="[
          podeMudar ? 'cursor-pointer' : 'cursor-not-allowed',
          trabalhando && 'pointer-events-none opacity-70',
        ]"
      >
        <div class="flex-1 min-w-0 flex flex-col gap-1">
          <span class="text-base font-medium text-n-slate-12">
            {{ tx('CHAVE') }}
          </span>
          <span class="text-sm text-n-slate-11">{{ tx('CHAVE_TEXTO') }}</span>
        </div>
        <span class="pt-1.5 shrink-0 scale-150 origin-top-right">
          <Switch v-model="valor" :disabled="travada" />
        </span>
      </label>

      <div
        class="flex items-start gap-2 pt-4 border-t border-n-weak text-sm"
        :class="estado.cor"
        role="status"
        aria-live="polite"
      >
        <Spinner v-if="estado.carregando" class="size-4 shrink-0 mt-0.5" />
        <Icon v-else :icon="estado.icone" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ estado.texto }}</span>
      </div>
      <div
        v-if="!podeMudar"
        class="flex items-start gap-2 text-sm text-n-slate-11"
      >
        <Icon icon="i-ph-lock-simple-bold" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('SO_LEITURA') }}</span>
      </div>
      <NextButton
        v-if="situacao === 'erro'"
        :label="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
        icon="i-ph-arrow-clockwise-bold"
        blue
        class="self-start !h-11"
        @click="emit('tentarDeNovo')"
      />
    </div>

    <div
      v-if="disponivel && (ligado || situacao === 'ligando')"
      class="flex flex-col gap-3"
    >
      <h3 class="mb-0 text-sm font-semibold text-n-slate-12">
        {{ tx('DICAS_TITULO') }}
      </h3>
      <ul class="mb-0 flex flex-col gap-2 text-sm text-n-slate-11">
        <li class="flex gap-2">
          <Icon icon="i-ph-browser-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_PAINEL') }}
        </li>
        <li class="flex gap-2">
          <Icon icon="i-ph-headset-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_FONE') }}
        </li>
        <li class="flex gap-2">
          <Icon icon="i-ph-video-camera-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_VIDEO') }}
        </li>
        <li class="flex gap-2">
          <Icon icon="i-ph-devices-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_APARELHOS') }}
        </li>
      </ul>
    </div>
  </div>
</template>
