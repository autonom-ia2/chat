<script setup>
// #3669 (tela 04) — "Atender ligações pelo painel" no desenho da tela nova do canal: o cartão com a chave, o "Pronto" verde
// e o limite de ligações feitas por dia. Mesmos dados e eventos do LigacoesDaCaixaVisual (a tela de sempre, sem a flag).
// #3748: no WhatsApp oficial com o celular conectado (`hibrido`), o motivo fala do celular lá em cima, e um número que já
// atende ligações por outro canal troca em um toque, quando a pessoa pode.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';
import CartaoDaParte from '../../canal/partes/CartaoDaParte.vue';
import ChaveDaParte from '../../canal/partes/ChaveDaParte.vue';

const props = defineProps({
  situacao: { type: String, required: true },
  ligado: { type: Boolean, default: false },
  disponivel: { type: Boolean, default: true },
  motivo: { type: String, default: '' },
  podeMudar: { type: Boolean, default: true },
  limiteLigado: { type: Boolean, default: false },
  liga: { type: Boolean, default: false },
  limitePorDia: { type: Number, default: 20 },
  feitasHoje: { type: Number, default: 0 },
  limiteSalvo: { type: Boolean, default: false },
  limiteNaoSalvo: { type: Boolean, default: false },
  hibrido: { type: Boolean, default: false },
  // #3748 (D3): o número já atende ligações por outro canal { id, nome }, e se esta pessoa pode trocar.
  outraCaixa: { type: Object, default: null },
  podeTrocar: { type: Boolean, default: false },
  // O canal, para o pedido de ajuda à equipe.
  inbox: { type: Object, default: null },
});

const emit = defineEmits([
  'alternar',
  'tentarDeNovo',
  'alternarLimite',
  'mudarLimite',
  'tentarSalvarLimite',
  'trocar',
  'religarCelular',
]);

const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tx = chave => t(`LIGACAO_NO_PAINEL.CAIXA.${chave}`);

const doCelularLaEmCima = computed(() =>
  ['hibrido_pausado', 'hibrido_desconectado'].includes(props.motivo)
);
// Por que não está pronta, no desenho da tela nova: o celular daqui (com o passo) ou a nossa equipe (com o pedido de ajuda).
const pendencia = computed(() => {
  if (props.motivo === 'hibrido_pausado') {
    return {
      titulo: tx('NOVA.PAUSADO_TITULO'),
      texto: tx('NOVA.PAUSADO_TEXTO'),
      religar: true,
    };
  }
  if (props.motivo === 'hibrido_desconectado') {
    return {
      titulo: tx('NOVA.DESCONECTADO_TITULO'),
      texto: tx('NOVA.DESCONECTADO_TEXTO'),
    };
  }
  return {
    titulo: tx('NOVA.PENDENTE_TITULO'),
    texto:
      props.motivo === 'conta_sem_motor_proprio'
        ? tx('NOVA.MOTIVO_CONTA_SEM_MOTOR_PROPRIO')
        : tx('NOVA.MOTIVO_MOTOR_SEM_LIGACOES'),
    ajuda: true,
  };
});

const trabalhando = computed(() =>
  ['ligando', 'desligando', 'trocando'].includes(props.situacao)
);
const titulo = computed(() =>
  props.hibrido ? tx('NOVA.TITULO_HIBRIDO') : tx('CHAVE')
);

// O limite: o número muda na hora e o servidor recebe o último (LigacoesDaCaixa). Campo de texto com teclado numérico.
const LIMITE_MINIMO = 1;
const LIMITE_MAXIMO = 999;
const texto = ref(String(props.limitePorDia));
watch(
  () => props.limitePorDia,
  novo => {
    texto.value = String(novo);
  }
);
const limitar = numero =>
  Math.min(LIMITE_MAXIMO, Math.max(LIMITE_MINIMO, numero));
const passo = delta => {
  const novo = limitar(props.limitePorDia + delta);
  if (novo !== props.limitePorDia) emit('mudarLimite', novo);
};
// Fora de 1 a 999 o campo espera a pessoa terminar de digitar; ao sair, fica o mais perto que vale.
const aoDigitar = evento => {
  const digitos = [...evento.target.value].filter(c => c >= '0' && c <= '9');
  texto.value = digitos.join('');
  const numero = Number(texto.value);
  if (texto.value && numero === limitar(numero)) emit('mudarLimite', numero);
};
const aoSair = () => {
  if (texto.value) {
    const numero = limitar(Number(texto.value));
    if (numero !== props.limitePorDia) emit('mudarLimite', numero);
  }
  texto.value = String(props.limitePorDia);
};
</script>

<template>
  <div data-ligacoes-cartao class="flex flex-col gap-4">
    <CartaoDaParte v-if="situacao === 'erro_leitura'" :titulo="titulo">
      <AvisoDaJornada tom="ambar" :titulo="tx('LEITURA_ERRO')">
        <template #acoes>
          <BotaoDaJornada
            secundario
            icone="i-lucide-refresh-cw"
            :rotulo="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
            @click="emit('tentarDeNovo')"
          />
        </template>
      </AvisoDaJornada>
    </CartaoDaParte>

    <CartaoDaParte v-else-if="!disponivel" :titulo="titulo">
      <AvisoDaJornada
        data-ligacoes-motivo
        :tom="doCelularLaEmCima ? 'ambar' : 'azul'"
        :icone="doCelularLaEmCima ? 'i-lucide-smartphone' : 'i-lucide-clock-3'"
        :titulo="pendencia.titulo"
        :texto="pendencia.texto"
      >
        <p class="m-0 text-sm text-n-slate-11">
          {{ hibrido ? tx('NOVA.ENQUANTO_ISSO') : tx('ENQUANTO_ISSO') }}
        </p>
        <template v-if="pendencia.religar && podeMudar" #acoes>
          <BotaoDaJornada
            data-religar-celular
            icone="i-lucide-power"
            :rotulo="tx('NOVA.RELIGAR')"
            @click="emit('religarCelular')"
          />
        </template>
        <template v-if="pendencia.ajuda" #rodape>
          <PedirAjudaAEquipe
            motivo="PENDENTE"
            prefixo="LIGACAO_NO_PAINEL.CAIXA.AJUDA"
            :caixa="inbox"
            :oficial="hibrido"
            discreto
          />
        </template>
      </AvisoDaJornada>
    </CartaoDaParte>

    <section
      v-else
      class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
    >
      <header
        class="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-4 gap-y-1"
      >
        <h3
          id="ligacoes-chave-titulo"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ titulo }}
        </h3>
        <p
          id="ligacoes-chave-texto"
          class="col-span-2 row-start-2 m-0 text-sm sm:col-span-1 text-n-slate-11"
        >
          {{ tx('NOVA.CHAVE_TEXTO') }}
        </p>
        <ChaveDaParte
          class="col-start-2 row-start-1 -my-2"
          data-chave-ligacoes
          :ligada="ligado"
          rotulo-id="ligacoes-chave-titulo"
          texto-id="ligacoes-chave-texto"
          :travada="trabalhando || !podeMudar"
          @update:ligada="emit('alternar')"
        />
      </header>

      <AvisoDaJornada
        v-if="outraCaixa"
        data-outra-caixa
        tom="ambar"
        icone="i-lucide-phone-forwarded"
        :titulo="
          t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.TITULO', {
            nome: outraCaixa.nome,
          })
        "
        :texto="
          [
            tx('OUTRA_CAIXA.TEXTO'),
            podeTrocar
              ? t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.TROCAR_TEXTO', {
                  nome: outraCaixa.nome,
                })
              : t('LIGACAO_NO_PAINEL.CAIXA.OUTRA_CAIXA.SEM_PERMISSAO', {
                  nome: outraCaixa.nome,
                }),
          ].join(' ')
        "
      >
        <template v-if="podeTrocar" #acoes>
          <BotaoDaJornada
            data-trocar-caixa
            icone="i-lucide-arrow-right-left"
            :rotulo="tx('OUTRA_CAIXA.TROCAR')"
            :carregando="situacao === 'trocando'"
            @click="emit('trocar')"
          />
        </template>
      </AvisoDaJornada>

      <p
        v-else-if="trabalhando"
        role="status"
        class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
      >
        <span
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4 mt-0.5 shrink-0"
          aria-hidden="true"
        />
        {{ situacao === 'desligando' ? tx('DESLIGANDO') : tx('LIGANDO') }}
      </p>

      <AvisoDaJornada
        v-else-if="situacao === 'erro'"
        tom="rubi"
        alerta
        :titulo="tx('ERRO')"
      >
        <template #acoes>
          <BotaoDaJornada
            secundario
            icone="i-lucide-refresh-cw"
            :rotulo="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
            @click="emit('tentarDeNovo')"
          />
        </template>
      </AvisoDaJornada>

      <div
        v-else-if="ligado"
        data-ligacoes-pronto
        role="status"
        class="flex items-start gap-3 px-4 py-4 rounded-xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6"
      >
        <span
          class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-teal-11"
          aria-hidden="true"
        >
          <span class="i-lucide-check size-4" />
        </span>
        <span class="flex flex-col gap-0.5">
          <span class="text-base font-semibold text-n-slate-12">
            {{ tx('NOVA.PRONTO_TITULO') }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ tx('NOVA.PRONTO_TEXTO') }}
          </span>
        </span>
      </div>
      <p v-else role="status" class="m-0 text-sm text-n-slate-11">
        {{ hibrido ? tx('NOVA.DESLIGADO') : tx('DESLIGADO') }}
      </p>
    </section>

    <section
      v-if="disponivel && ligado && liga && situacao !== 'erro_leitura'"
      data-limite-de-ligacoes
      class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
    >
      <header
        class="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-4 gap-y-1"
      >
        <h3
          id="ligacoes-limite-titulo"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ tx('NOVA.LIMITE_TITULO') }}
        </h3>
        <p
          id="ligacoes-limite-texto"
          class="col-span-2 row-start-2 m-0 text-sm sm:col-span-1 text-n-slate-11"
        >
          {{ tx('NOVA.LIMITE_TEXTO') }}
        </p>
        <ChaveDaParte
          class="col-start-2 row-start-1 -my-2"
          data-chave-limite
          :ligada="limiteLigado"
          rotulo-id="ligacoes-limite-titulo"
          texto-id="ligacoes-limite-texto"
          :travada="!podeMudar"
          @update:ligada="emit('alternarLimite')"
        />
      </header>
      <div v-if="limiteLigado" class="flex flex-wrap items-center gap-3">
        <div
          class="inline-flex items-center overflow-hidden rounded-xl ring-1 ring-inset ring-n-slate-7"
        >
          <button
            type="button"
            class="grid min-h-11 min-w-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            :aria-label="tx('LIMITE_MENOS')"
            :disabled="!podeMudar || limitePorDia <= 1"
            @click="passo(-1)"
          >
            <span class="i-lucide-minus size-4" aria-hidden="true" />
          </button>
          <input
            data-limite-valor
            :value="texto"
            type="text"
            inputmode="numeric"
            :aria-label="tx('LIMITE_POR_DIA')"
            :disabled="!podeMudar"
            class="!w-16 text-lg font-semibold text-center !border-0 !mb-0 !h-11 !rounded-none !shadow-none !px-0 !py-0 tabular-nums min-h-11 !bg-transparent text-n-slate-12 focus:outline-none focus:ring-2 focus:ring-inset focus:ring-n-blue-8"
            @input="aoDigitar"
            @blur="aoSair"
          />
          <button
            type="button"
            class="grid min-h-11 min-w-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            :aria-label="tx('LIMITE_MAIS')"
            :disabled="!podeMudar || limitePorDia >= 999"
            @click="passo(1)"
          >
            <span class="i-lucide-plus size-4" aria-hidden="true" />
          </button>
        </div>
        <span class="text-sm text-n-slate-12">{{ tx('LIMITE_POR_DIA') }}</span>
        <span
          v-if="limiteSalvo"
          role="status"
          class="flex items-center gap-1 text-sm font-semibold text-n-teal-11"
        >
          <span class="i-lucide-check size-4" aria-hidden="true" />
          {{ tx('LIMITE_SALVO') }}
        </span>
        <span class="text-sm basis-full text-n-slate-11">
          {{
            t('LIGACAO_NO_PAINEL.CAIXA.LIMITE_HOJE', {
              feitas: feitasHoje,
              limite: limitePorDia,
            })
          }}
        </span>
      </div>
      <p v-else class="m-0 text-sm text-n-slate-11">{{ tx('SEM_LIMITE') }}</p>
      <AvisoDaJornada
        v-if="limiteNaoSalvo"
        tom="ambar"
        :titulo="tx('LIMITE_NAO_SALVO')"
      >
        <template #acoes>
          <BotaoDaJornada
            secundario
            :rotulo="t('LIGACAO_NO_PAINEL.CARTAO.TENTAR_DE_NOVO')"
            @click="emit('tentarSalvarLimite')"
          />
        </template>
      </AvisoDaJornada>
    </section>
  </div>
</template>
