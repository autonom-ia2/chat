<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import ToggleSwitch from 'dashboard/components-next/toggle-switch/ToggleSwitch.vue';
import { SITUACAO, situacaoDoAviso } from '../../../carteira/avisoAoCliente';
import SeloDeEstado from '../../comum/SeloDeEstado.vue';
import AvisoVivo from '../../ficha/AvisoVivo.vue';
import BotaoDeAbrir from './BotaoDeAbrir.vue';

// #4143 — o cartão "Lembrar o cliente no WhatsApp": um toque liga, e o toque já
// guarda (não espera o Salvar da tela). Os textos vêm prontos do servidor. O
// WhatsApp já vem escolhido, e a escolha só aparece com mais de um. O preço e a
// autorização da Meta só aparecem quando ela ainda falta.
// Ligado e sem sair, o selo ao lado do título e a frase dizem por quê, e um
// botão só resolve. Só o toque de quem leu o preço autoriza (`autorizar`):
// trocar de WhatsApp nunca aceita custo.
const props = defineProps({
  // Ver carteira/avisoAoCliente.js.
  aviso: { type: Object, required: true },
  // O que está a caminho do servidor (carteira/useAjustesDaRenovacao.js).
  mudando: { type: String, default: '' },
  // A frase do que não deu certo, quando há.
  erro: { type: String, default: '' },
});
const emit = defineEmits(['mudar', 'conectar', 'reconectar']);

const { t } = useI18n();
const ta = (chave, valores, plural) =>
  t(`AVISO_DE_RENOVACAO.${chave}`, valores, plural);
const id = useId();
const vendo = ref(false);
const lendo = ref(false);

const situacao = computed(() => situacaoDoAviso(props.aviso));
const semWhatsapp = computed(() => situacao.value === SITUACAO.SEM_WHATSAPP);
const autorizacao = computed(() => props.aviso.autorizacao);
const maisDeUm = computed(() => props.aviso.caixas.length > 1);
// O preço vem antes de quem pode autorizar ligar.
const mostraCusto = computed(
  () =>
    situacao.value === SITUACAO.DESLIGADO && Boolean(autorizacao.value?.pode)
);
const mostraAutorizacao = computed(
  () =>
    mostraCusto.value ||
    (!props.mudando && situacao.value === SITUACAO.AUTORIZAR)
);
// O preço de propaganda autoriza outra coisa: os envios de divulgação.
const DIVULGACAO = 'marketing';
const custo = computed(() =>
  autorizacao.value.marca === DIVULGACAO
    ? ta('CUSTO_DIVULGACAO', autorizacao.value)
    : ta('CUSTO', autorizacao.value)
);

const autorizar = () => emit('mudar', { ligado: true, autorizar: true });
const mudarChave = ligado =>
  emit('mudar', { ligado, autorizar: ligado && mostraCusto.value });

// Por situação: o selo, a frase e, quando algo impede de sair, o botão.
const PAINEIS = {
  [SITUACAO.LIGADO]: () => ({
    selo: ta('SELO.LIGADO'),
    tom: 'verde',
    frase: ta(
      'LIGADO',
      { count: props.aviso.nestaSemana },
      props.aviso.nestaSemana
    ),
  }),
  [SITUACAO.EM_ANALISE]: () => ({
    selo: ta('SELO.ESPERANDO'),
    tom: 'neutro',
    frase: ta('EM_ANALISE'),
  }),
  [SITUACAO.AUTORIZAR]: () => ({
    selo: ta('SELO.AUTORIZAR'),
    tom: 'ambar',
    frase: ta('FALTA_AUTORIZAR', { preco: autorizacao.value.preco }),
    botao: ta('AUTORIZAR'),
    acao: autorizar,
  }),
  [SITUACAO.PEDIR_AUTORIZACAO]: () =>
    autorizacao.value.pedida
      ? { selo: ta('SELO.AUTORIZAR'), tom: 'ambar', frase: ta('PEDIDA') }
      : {
          selo: ta('SELO.AUTORIZAR'),
          tom: 'ambar',
          frase: ta('FALTA_PEDIR'),
          botao: ta('PEDIR'),
          acao: () => emit('mudar', { ligado: true }),
        },
  [SITUACAO.CAIU]: () => ({
    selo: ta('SELO.PARADO'),
    tom: 'vermelho',
    frase: ta('CAIU'),
    botao: ta('CONECTAR_DE_NOVO'),
    acao: () => emit('reconectar', props.aviso.caixaId),
  }),
  // Com outro WhatsApp na conta, a escolha logo abaixo já é a saída.
  [SITUACAO.RECUSADO]: () => ({
    selo: ta('SELO.PARADO'),
    tom: 'vermelho',
    frase: ta(maisDeUm.value ? 'RECUSADO_ESCOLHA' : 'RECUSADO'),
    botao: maisDeUm.value ? '' : ta('CONECTAR_OUTRO'),
    acao: () => emit('conectar'),
  }),
};
// Com o toque a caminho, só o selo diz o que está acontecendo: a frase e o
// botão de antes já não valem.
const A_CAMINHO = {
  ligar: () => ta('SELO.LIGANDO'),
  autorizar: () => ta('SELO.LIGANDO'),
  desligar: () => ta('SELO.DESLIGANDO'),
  mudar: () => ta('SELO.TROCANDO'),
  pedir: () => ta('SELO.PEDINDO'),
};
const painel = computed(() =>
  props.mudando
    ? { selo: A_CAMINHO[props.mudando](), tom: 'neutro', frase: '' }
    : (PAINEIS[situacao.value]?.() ?? null)
);

// O leitor de tela ouve o que mudou depois do toque; a tela que acaba de abrir
// ele lê sozinho.
const anuncio = ref('');
watch(
  () => (painel.value ? `${painel.value.selo}. ${painel.value.frase}` : ''),
  novo => {
    if (!props.mudando) anuncio.value = novo;
  }
);

const opcoesDeCaixa = computed(() =>
  props.aviso.caixas.map(({ id: value, nome }) => ({ value, label: nome }))
);
</script>

<template>
  <section
    data-carteira="aviso-ao-cliente"
    :data-situacao="situacao"
    :aria-labelledby="`${id}-titulo`"
    class="flex flex-col min-w-0 gap-4 p-4 border shadow-sm rounded-2xl border-n-weak bg-n-solid-1 md:p-6"
  >
    <AvisoVivo :texto="anuncio" />
    <div class="flex items-start gap-4">
      <span
        class="hidden size-12 shrink-0 place-items-center rounded-xl bg-n-teal-3 sm:grid"
        aria-hidden="true"
      >
        <span class="i-woot-whatsapp size-7 text-n-teal-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-2">
        <!-- No celular o selo desce para a linha dele: na do título, a chave
             mudaria de lugar no toque. -->
        <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
          <h2
            :id="`${id}-titulo`"
            class="flex-1 min-w-0 m-0 text-xl font-semibold tracking-tight sm:flex-none text-n-slate-12"
          >
            {{ ta('TITULO') }}
          </h2>
          <div
            v-if="painel"
            class="flex order-last basis-full sm:order-none sm:basis-auto"
          >
            <SeloDeEstado :tom="painel.tom" data-carteira="selo-do-aviso">
              <span class="text-sm text-n-slate-12">{{ painel.selo }}</span>
            </SeloDeEstado>
          </div>
          <ToggleSwitch
            v-if="!semWhatsapp"
            class="-my-2 sm:ms-auto"
            :model-value="aviso.ligado"
            :label="ta('TITULO')"
            :described-by="`${id}-o-que`"
            :disabled="Boolean(mudando)"
            @update:model-value="mudarChave"
          />
        </div>
        <p :id="`${id}-o-que`" class="m-0 text-base text-n-slate-11">
          {{ ta('O_QUE') }}
        </p>
      </div>
    </div>

    <div v-if="semWhatsapp" class="flex flex-col items-start gap-4 sm:ps-16">
      <p class="m-0 text-base text-n-slate-12">{{ ta('SEM_WHATSAPP') }}</p>
      <Button
        size="lg"
        icon="i-lucide-plus"
        class="w-full sm:w-auto"
        data-carteira="conectar-whatsapp"
        :label="ta('CONECTAR')"
        @click="emit('conectar')"
      />
    </div>

    <div v-else class="flex flex-col gap-4 sm:ps-16">
      <p
        v-if="painel?.frase"
        data-carteira="estado-do-aviso"
        class="m-0 text-base font-medium text-n-slate-12"
      >
        {{ painel.frase }}
      </p>
      <p
        v-if="erro"
        role="alert"
        data-carteira="erro-do-aviso"
        class="m-0 text-base font-medium text-n-ruby-11"
      >
        {{ erro }}
      </p>
      <Button
        v-if="painel?.botao"
        size="lg"
        class="w-full sm:self-start sm:w-auto"
        data-carteira="resolver-aviso"
        :label="painel.botao"
        @click="painel.acao"
      />

      <div
        v-if="maisDeUm"
        data-carteira="escolher-caixa-do-aviso"
        class="flex flex-col gap-2"
      >
        <label :for="`${id}-caixa`" class="text-base text-n-slate-12">
          {{ ta('POR_QUAL') }}
        </label>
        <ChoiceSelect
          variante="campo"
          :trigger-id="`${id}-caixa`"
          :model-value="aviso.caixaId"
          :options="opcoesDeCaixa"
          :aria-label="ta('POR_QUAL')"
          wrap-selected
          @update:model-value="
            emit('mudar', { ligado: aviso.ligado, caixaId: $event })
          "
        />
      </div>

      <div v-if="mostraAutorizacao" class="flex flex-col">
        <p
          v-if="mostraCusto"
          data-carteira="custo-do-aviso"
          class="m-0 text-base text-n-slate-11"
        >
          {{ custo }}
        </p>
        <BotaoDeAbrir
          v-model="lendo"
          data-carteira="ler-autorizacao"
          :controla="`${id}-autorizacao`"
          :rotulo="ta(lendo ? 'FECHAR_AUTORIZACAO' : 'LER_AUTORIZACAO')"
        />
        <p
          v-if="lendo"
          :id="`${id}-autorizacao`"
          data-carteira="texto-da-autorizacao"
          class="m-0 text-base text-n-slate-11"
        >
          {{ autorizacao.texto }}
        </p>
      </div>

      <div class="flex flex-col gap-4">
        <BotaoDeAbrir
          v-model="vendo"
          data-carteira="ver-mensagens"
          :controla="`${id}-mensagens`"
          :rotulo="ta(vendo ? 'FECHAR' : 'VER')"
        />
        <ol
          v-if="vendo"
          :id="`${id}-mensagens`"
          class="flex flex-col gap-4 p-0 m-0 list-none"
        >
          <li
            v-for="mensagem in aviso.mensagens"
            :key="mensagem.dias"
            data-carteira="mensagem-do-aviso"
            class="flex flex-col gap-2"
          >
            <span class="text-sm font-medium text-n-slate-11">
              {{ ta('DIAS_ANTES', { dias: mensagem.dias }) }}
            </span>
            <p
              class="max-w-lg px-4 py-3 m-0 text-base rounded-2xl rounded-ss-sm bg-n-teal-3 text-n-slate-12"
            >
              {{ mensagem.texto }}
            </p>
            <div
              v-if="aviso.botoes.length"
              data-carteira="botoes-do-aviso"
              class="flex flex-wrap gap-2"
            >
              <span
                v-for="botao in aviso.botoes"
                :key="botao"
                class="px-4 py-2 text-sm font-medium border rounded-xl border-n-weak text-n-slate-12"
              >
                {{ botao }}
              </span>
            </div>
          </li>
        </ol>
      </div>
    </div>
  </section>
</template>
