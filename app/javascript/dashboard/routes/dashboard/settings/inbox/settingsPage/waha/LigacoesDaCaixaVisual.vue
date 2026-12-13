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
import LigacoesSoNoCelular from './LigacoesSoNoCelular.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

const props = defineProps({
  situacao: { type: String, required: true },
  ligado: { type: Boolean, default: false },
  disponivel: { type: Boolean, default: true },
  motivo: { type: String, default: '' },
  podeMudar: { type: Boolean, default: true },
  // Limite de ligações feitas por dia (#3509): opção da própria empresa, desligada por padrão.
  limiteLigado: { type: Boolean, default: false },
  // O motor da caixa liga para o cliente ("place" em callsFeatures): sem isso, o limite não tem o que limitar e não aparece.
  liga: { type: Boolean, default: false },
  limitePorDia: { type: Number, default: 20 },
  // Ligações feitas hoje nesta caixa (para mostrar quanto já foi usado).
  feitasHoje: { type: Number, default: 0 },
  // Acabou de salvar o número: confirma na hora, sem botão de salvar.
  limiteSalvo: { type: Boolean, default: false },
  // O servidor não gravou o limite: o número voltou ao que estava e a pessoa pode tentar de novo.
  limiteNaoSalvo: { type: Boolean, default: false },
  // #3748 (D3): o número já atende ligações por outro canal { id, nome }, e se esta pessoa pode trocar.
  outraCaixa: { type: Object, default: null },
  podeTrocar: { type: Boolean, default: false },
  // #3748: o WhatsApp oficial com o celular conectado (coexistência). A ligação que o cliente faz do celular dele toca só
  // no celular da empresa: a tela não promete tocar aqui e diz isso no aviso (LigacoesSoNoCelular).
  hibrido: { type: Boolean, default: false },
  // O canal, para o pedido à equipe.
  inbox: { type: Object, default: null },
});

const emit = defineEmits([
  'alternar',
  'tentarDeNovo',
  'alternarLimite',
  'mudarLimite',
  'tentarSalvarLimite',
  'trocar',
]);

const LIMITE_MINIMO = 1;
const LIMITE_MAXIMO = 999;
const limite = computed({
  get: () => props.limiteLigado,
  set: () => emit('alternarLimite'),
});
const mudarLimite = passo => {
  const novo = Math.min(
    LIMITE_MAXIMO,
    Math.max(LIMITE_MINIMO, props.limitePorDia + passo)
  );
  if (novo !== props.limitePorDia) emit('mudarLimite', novo);
};
const digitarLimite = evento => {
  const novo = Number.parseInt(evento.target.value, 10);
  if (Number.isFinite(novo))
    emit('mudarLimite', Math.min(LIMITE_MAXIMO, Math.max(LIMITE_MINIMO, novo)));
};

const TEXTO_DO_MOTIVO = {
  conta_sem_motor_proprio: 'MOTIVO_CONTA_SEM_MOTOR_PROPRIO',
  motor_sem_ligacoes: 'MOTIVO_MOTOR_SEM_LIGACOES',
  hibrido_pausado: 'MOTIVO_HIBRIDO_PAUSADO',
  hibrido_desconectado: 'MOTIVO_HIBRIDO_DESCONECTADO',
};

// #3731: quem resolve é a equipe da plataforma; o pedido já vai pronto. As pausas do híbrido são da própria empresa.
const DA_EQUIPE = ['conta_sem_motor_proprio', 'motor_sem_ligacoes'];
const daEquipe = computed(
  () => !props.motivo || DA_EQUIPE.includes(props.motivo)
);

const { t } = useI18n();
const tx = chave => t(`LIGACAO_NO_PAINEL.CAIXA.${chave}`);

const trabalhando = computed(() =>
  ['ligando', 'desligando', 'trocando'].includes(props.situacao)
);
const travada = computed(() => trabalhando.value || !props.podeMudar);
// O motor que só atende (sem "place") não promete ligar para o cliente (#3509).
const subtitulo = computed(() =>
  props.liga ? tx('SUBTITULO_LIGA') : tx('SUBTITULO')
);
const nomeDaChave = computed(() =>
  props.liga ? tx('CHAVE_LIGA') : tx('CHAVE')
);
// No híbrido, ligada, a linha de estado já diz o que fazer: a chave não repete.
const textoDaChave = computed(() => {
  if (props.hibrido) {
    if (props.ligado) return '';
    return props.liga
      ? t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.DESLIGADA_LIGA')
      : t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.DESLIGADA');
  }
  return props.liga ? tx('CHAVE_TEXTO_LIGA') : tx('CHAVE_TEXTO');
});
const textoLigado = computed(() => {
  if (!props.hibrido) return tx('LIGADO');
  return props.liga
    ? t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.LIGADA_LIGA')
    : t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.LIGADA');
});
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
        texto: textoLigado.value,
        cor: 'text-n-teal-11',
        icone: 'i-ph-check-circle-fill',
      };
    case 'erro':
      return {
        texto: tx('ERRO'),
        apoio: tx('ERRO_TEXTO'),
        cor: 'text-n-ruby-11',
        icone: 'i-ph-warning-circle-fill',
      };
    default:
      // #3748: no Híbrido desligado, a linha do celular logo abaixo já diz onde toca; repetir aqui confunde.
      if (props.hibrido && props.disponivel) return null;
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
      <p v-if="!hibrido" class="mb-0 text-sm text-n-slate-11">
        {{ subtitulo }}
      </p>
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
        <span class="text-n-slate-11">
          {{ hibrido ? tx('NOVA.ENQUANTO_ISSO') : tx('ENQUANTO_ISSO') }}
        </span>
        <PedirAjudaAEquipe
          v-if="daEquipe"
          class="mt-1"
          motivo="PENDENTE"
          prefixo="LIGACAO_NO_PAINEL.CAIXA.AJUDA"
          :caixa="inbox"
          :oficial="hibrido"
          discreto
        />
      </div>
    </div>

    <div
      v-else
      class="flex flex-col gap-4 p-5 rounded-2xl bg-n-solid-1 outline outline-1 outline-n-weak"
    >
      <label
        class="flex gap-4 min-h-11"
        :class="[
          textoDaChave ? 'items-start' : 'items-center',
          podeMudar ? 'cursor-pointer' : 'cursor-not-allowed',
          trabalhando && 'pointer-events-none opacity-70',
        ]"
      >
        <div class="flex-1 min-w-0 flex flex-col gap-1">
          <span class="text-base font-medium text-n-slate-12">
            {{ nomeDaChave }}
          </span>
          <span v-if="textoDaChave" class="text-sm text-n-slate-11">
            {{ textoDaChave }}
          </span>
        </div>
        <span
          class="shrink-0 scale-150"
          :class="textoDaChave ? 'pt-1.5 origin-top-right' : 'origin-right'"
        >
          <Switch v-model="valor" :disabled="travada" />
        </span>
      </label>

      <div
        v-if="outraCaixa"
        data-outra-caixa
        class="flex flex-col gap-3 p-4 text-sm rounded-xl bg-n-amber-2 outline outline-1 outline-n-amber-6"
        role="status"
      >
        <span class="text-base font-medium text-n-slate-12">
          {{
            t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.TITULO', {
              nome: outraCaixa.nome,
            })
          }}
        </span>
        <span class="text-n-slate-12">
          {{
            podeTrocar
              ? t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.TROCAR_TEXTO', {
                  nome: outraCaixa.nome,
                })
              : t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.SEM_PERMISSAO', {
                  nome: outraCaixa.nome,
                })
          }}
        </span>
        <NextButton
          v-if="podeTrocar"
          data-trocar-caixa
          :label="t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.TROCAR')"
          icon="i-ph-arrows-left-right-bold"
          blue
          class="self-start !h-11"
          :is-loading="situacao === 'trocando'"
          @click="emit('trocar')"
        />
      </div>
      <!-- A região viva fica sempre montada: no Híbrido desligado a linha some da vista (o aviso abaixo diz onde toca),
      mas o leitor de tela ainda ouve que desligou. -->
      <div
        data-estado-da-chave
        :class="
          estado
            ? [
                'flex items-start gap-2 pt-4 border-t border-n-weak text-sm',
                estado.cor,
              ]
            : 'sr-only'
        "
        role="status"
        aria-live="polite"
      >
        <template v-if="estado">
          <Spinner v-if="estado.carregando" class="size-4 shrink-0 mt-0.5" />
          <Icon v-else :icon="estado.icone" class="size-4 shrink-0 mt-0.5" />
          <span class="flex-1">
            {{ estado.texto }}
            <!-- #3832: o resto do erro em cinza; o vermelho fica no ícone e na primeira frase. -->
            <span v-if="estado.apoio" class="text-n-slate-11">
              {{ estado.apoio }}
            </span>
          </span>
        </template>
        <span v-else>{{ tx('DESLIGADO') }}</span>
      </div>
      <!-- #3748: logo abaixo do estado, dentro do bloco da chave, como na tela nova. -->
      <LigacoesSoNoCelular
        v-if="
          hibrido &&
          disponivel &&
          !outraCaixa &&
          !['erro', 'erro_leitura'].includes(situacao)
        "
        :pode-mudar="podeMudar"
        :inbox="inbox"
      />
      <div
        v-if="!podeMudar"
        class="flex items-start gap-2 text-sm text-n-slate-11"
      >
        <Icon icon="i-ph-lock-simple-bold" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('SO_LEITURA') }}</span>
      </div>
      <div v-if="situacao === 'erro'" class="flex flex-wrap items-center gap-3">
        <NextButton
          :label="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
          icon="i-ph-arrow-clockwise-bold"
          blue
          class="self-start !h-11"
          @click="emit('tentarDeNovo')"
        />
        <PedirAjudaAEquipe
          motivo="NAO_MUDOU"
          prefixo="LIGACAO_NO_PAINEL.CAIXA.AJUDA"
          :caixa="inbox"
          :oficial="hibrido"
          discreto
        />
      </div>
    </div>

    <div
      v-if="disponivel && ligado && liga && situacao !== 'erro_leitura'"
      class="flex flex-col gap-4 p-5 rounded-2xl bg-n-solid-1 outline outline-1 outline-n-weak"
      data-limite-de-ligacoes
    >
      <label
        class="flex items-start gap-4 min-h-11"
        :class="podeMudar ? 'cursor-pointer' : 'cursor-not-allowed'"
      >
        <div class="flex-1 min-w-0 flex flex-col gap-1">
          <span class="text-base font-medium text-n-slate-12">
            {{ tx('LIMITE') }}
          </span>
          <span class="text-sm text-n-slate-11">{{ tx('LIMITE_TEXTO') }}</span>
        </div>
        <span class="pt-1.5 shrink-0 scale-150 origin-top-right">
          <Switch v-model="limite" :disabled="!podeMudar" />
        </span>
      </label>
      <div
        v-if="limiteLigado"
        class="flex flex-wrap items-center gap-3 pt-4 border-t border-n-weak"
      >
        <span class="text-sm text-n-slate-12">{{ tx('LIMITE_ATE') }}</span>
        <div class="flex items-center gap-1">
          <NextButton
            icon="i-ph-minus-bold"
            slate
            faded
            class="!size-11"
            :aria-label="tx('LIMITE_MENOS')"
            :disabled="!podeMudar || limitePorDia <= 1"
            @click="mudarLimite(-1)"
          />
          <input
            :value="limitePorDia"
            type="number"
            inputmode="numeric"
            min="1"
            max="999"
            class="!mb-0 !w-20 !h-11 text-center text-base tabular-nums [appearance:textfield] [&::-webkit-inner-spin-button]:appearance-none [&::-webkit-outer-spin-button]:appearance-none"
            :aria-label="tx('LIMITE_POR_DIA')"
            :disabled="!podeMudar"
            @change="digitarLimite"
          />
          <NextButton
            icon="i-ph-plus-bold"
            slate
            faded
            class="!size-11"
            :aria-label="tx('LIMITE_MAIS')"
            :disabled="!podeMudar"
            @click="mudarLimite(1)"
          />
        </div>
        <span class="text-sm text-n-slate-12">{{ tx('LIMITE_POR_DIA') }}</span>
        <span
          v-if="limiteSalvo"
          class="flex items-center gap-1 text-sm text-n-teal-11"
          role="status"
        >
          <Icon icon="i-ph-check-bold" class="size-4" />
          {{ tx('LIMITE_SALVO') }}
        </span>
        <span class="basis-full text-sm text-n-slate-11">
          {{
            t('LIGACAO_NO_PAINEL.CAIXA.LIMITE_HOJE', {
              feitas: feitasHoje,
              limite: limitePorDia,
            })
          }}
        </span>
      </div>
      <div
        v-else
        class="flex items-start gap-2 pt-4 border-t border-n-weak text-sm text-n-slate-11"
      >
        <Icon icon="i-ph-infinity-bold" class="size-4 shrink-0 mt-0.5" />
        <span class="flex-1">{{ tx('SEM_LIMITE') }}</span>
      </div>
      <div
        v-if="limiteNaoSalvo"
        class="flex flex-wrap items-center gap-x-3 gap-y-2 rounded-xl bg-n-amber-2 px-3 py-2 text-sm text-n-amber-12 outline outline-1 outline-n-amber-6"
        role="status"
      >
        <Icon icon="i-ph-warning-circle-bold" class="size-4 shrink-0" />
        <span class="flex-1">{{ tx('LIMITE_NAO_SALVO') }}</span>
        <NextButton
          :label="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
          slate
          faded
          class="!h-11"
          @click="emit('tentarSalvarLimite')"
        />
      </div>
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
          {{ hibrido ? tx('HIBRIDO.DICA_PAINEL') : tx('DICA_PAINEL') }}
        </li>
        <li v-if="liga" class="flex gap-2">
          <Icon
            icon="i-ph-phone-outgoing-bold"
            class="size-4 shrink-0 mt-0.5"
          />
          {{ tx('DICA_LIGAR') }}
        </li>
        <li class="flex gap-2">
          <Icon icon="i-ph-headset-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_FONE') }}
        </li>
        <li class="flex gap-2">
          <Icon icon="i-ph-video-camera-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_VIDEO') }}
        </li>
        <li v-if="!hibrido" class="flex gap-2">
          <Icon icon="i-ph-devices-bold" class="size-4 shrink-0 mt-0.5" />
          {{ tx('DICA_APARELHOS') }}
        </li>
      </ul>
    </div>
  </div>
</template>
