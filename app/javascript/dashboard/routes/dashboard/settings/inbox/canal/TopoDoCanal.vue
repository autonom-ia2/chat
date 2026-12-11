<script setup>
// #3669 — o topo da tela do canal, na moldura da lista de canais e da jornada Conectar: o "voltar", o topo escuro com o
// logo, o tipo, o nome, o endereço e o selo (os mesmos textos da lista), e "Ver as conversas". Quando há problema, o topo
// ganha um cartão branco com o que aconteceu (a mesma frase do cartão da lista) e um passo só. Em conserto é nosso:
// âmbar, sem botão. Quem não pode resolver lê a quem pedir.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import CanaisHeroi from '../canais/CanaisHeroi.vue';
import LogoDoCanal from '../canais/LogoDoCanal.vue';
import NumeroComBandeira from '../canais/NumeroComBandeira.vue';
import { useConsertoDoCanal } from '../canais/useConsertoDoCanal';
import {
  ESTADOS,
  SELOS,
  nomeEEndereco,
  tipoDoCanal,
} from '../canais/estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeConectar: { type: Boolean, default: false },
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
  // O login da plataforma está abrindo: o botão espera e diz isso.
  abrindo: { type: Boolean, default: false },
  // A saúde da conta não abriu duas vezes seguidas: o cartão diz onde pedir ajuda.
  ajuda: { type: Boolean, default: false },
});

const emit = defineEmits(['resolver']);

const { t } = useI18n();
const route = useRoute();

const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const selo = computed(() => SELOS[props.estado]);
// Conferindo a saúde não é problema: o selo fica neutro e não há cartão.
const comProblema = computed(
  () => ![ESTADOS.FUNCIONANDO, ESTADOS.CONFERINDO_SAUDE].includes(props.estado)
);
const emConserto = computed(() => props.estado === ESTADOS.EM_CONSERTO);
// Atenção, não queda: a saúde da conta mostra um problema ou não abriu agora (#3669, A1). Âmbar, como o selo.
const atencao = computed(() =>
  [ESTADOS.VER_SAUDE, ESTADOS.SAUDE_SEM_RESPOSTA].includes(props.estado)
);

const { frase, acao, temPermissao, conserto } = useConsertoDoCanal(() => props);

const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
const conversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
</script>

<template>
  <div class="flex flex-col gap-6" data-topo-do-canal>
    <router-link
      :to="listaDeCanais"
      data-voltar
      class="inline-flex items-center self-start gap-2 px-1 -mx-1 text-sm font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    >
      <span
        class="i-lucide-arrow-left size-4 rtl:rotate-180"
        aria-hidden="true"
      />
      {{ $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
    </router-link>

    <CanaisHeroi :frase="exibicao.nome" :rotulo="tipo" compacto>
      <template #logo>
        <LogoDoCanal :caixa="caixa" no-escuro />
      </template>
      <template #apoio>
        <p class="flex flex-wrap items-center gap-x-3 gap-y-2">
          <bdi
            v-if="exibicao.endereco"
            dir="auto"
            class="break-all select-text"
            data-endereco
          >
            <NumeroComBandeira :texto="exibicao.endereco" />
          </bdi>
          <span
            class="inline-flex items-center gap-1.5 px-2.5 py-0.5 text-sm font-semibold rounded-full bg-white text-n-heroi"
            :data-selo="estado"
          >
            <span
              class="rounded-full size-2"
              :class="selo.ponto"
              aria-hidden="true"
            />
            {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
          </span>
        </p>
      </template>
      <template #acao>
        <router-link
          :to="conversas"
          data-ver-conversas
          class="inline-flex items-center gap-2 px-4 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-white/10 ring-1 ring-inset ring-white/25 hover:bg-white/15 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
        >
          <span class="i-lucide-message-square size-4" aria-hidden="true" />
          {{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS') }}
        </router-link>
      </template>
      <template v-if="comProblema" #destaque>
        <div
          role="status"
          class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12 md:p-6"
          data-problema
        >
          <span
            class="grid shrink-0 rounded-xl size-10 place-items-center"
            :class="
              emConserto || atencao
                ? 'bg-n-amber-3 text-n-amber-11'
                : 'bg-n-ruby-3 text-n-ruby-11'
            "
            aria-hidden="true"
          >
            <span
              class="size-5"
              :class="
                emConserto
                  ? 'i-lucide-wrench'
                  : atencao
                    ? 'i-lucide-triangle-alert'
                    : 'i-lucide-circle-alert'
              "
            />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-3">
            <p class="m-0 text-base font-semibold" data-frase>{{ frase }}</p>
            <p
              v-if="acao && !temPermissao"
              class="m-0 text-sm text-n-slate-11"
              data-sem-permissao
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CARTAO.SEM_PERMISSAO') }}
            </p>
            <button
              v-if="conserto"
              type="button"
              data-resolver
              class="inline-flex items-center self-start justify-center gap-2 px-5 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 disabled:opacity-70 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
              :disabled="abrindo"
              :aria-busy="abrindo"
              @click="emit('resolver', conserto.destino)"
            >
              <span
                v-if="abrindo"
                class="i-lucide-loader-circle size-4 animate-spin"
                aria-hidden="true"
              />
              {{
                abrindo
                  ? estado === ESTADOS.SAUDE_SEM_RESPOSTA
                    ? $t('CANAIS_DE_ATENDIMENTO.CARTAO.CONFERINDO')
                    : $t('CANAIS_DE_ATENDIMENTO.CANAL.ABRINDO')
                  : conserto.rotulo
              }}
            </button>
            <p v-if="ajuda" class="m-0 text-sm text-n-slate-11" data-ajuda>
              {{ $t('CANAIS_DE_ATENDIMENTO.CARTAO.SAUDE_AJUDA') }}
            </p>
          </div>
        </div>
      </template>
    </CanaisHeroi>
  </div>
</template>
