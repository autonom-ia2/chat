<script setup>
// #3669 — o topo da tela do canal, na moldura da lista de canais e da jornada Conectar: o "voltar", o topo escuro com o
// logo, o tipo, o nome, o endereço e o selo (os mesmos textos da lista), e "Ver as conversas". Quando há problema, o topo
// ganha o cartão branco com o que aconteceu e um passo só (CartaoDoProblema).
// #3776: nas partes (tudo menos a Visão geral), o topo é enxuto: uma faixa escura de uma linha com o voltar, o logo, o
// nome, o selo e "Ver as conversas" (ícone no celular). Assim a parte começa na primeira tela. O cartão do problema
// continua logo abaixo da faixa: o passo para resolver nunca some.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import CanaisHeroi from '../canais/CanaisHeroi.vue';
import LogoDoCanal from '../canais/LogoDoCanal.vue';
import NumeroComBandeira from '../canais/NumeroComBandeira.vue';
import CartaoDoProblema from './CartaoDoProblema.vue';
import {
  ESTADOS,
  SELOS,
  nomeEEndereco,
  tipoDoCanal,
} from '../canais/estadoDoCanal';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeConectar: { type: Boolean, default: false },
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
  abrindo: { type: Boolean, default: false },
  erroDoLogin: { type: String, default: '' },
  falhasDoLogin: { type: Number, default: 0 },
  quemResolve: { type: String, default: '' },
  // #3850: o "Escrever para X" de quem não pode resolver, dentro do cartão do problema.
  pedido: { type: Object, default: null },
  aviso: { type: Object, default: null },
  ajuda: { type: Boolean, default: false },
  // #3776: a faixa de uma linha das partes, no lugar do topo grande da Visão geral.
  enxuto: { type: Boolean, default: false },
  // #4147: a conexão, logo abaixo, está falando com a pessoa (o QR Code, ou o "Pronto" com os botões).
  conexaoResponde: { type: Boolean, default: false },
});

const emit = defineEmits(['resolver', 'aviso']);

const { t } = useI18n();
const route = useRoute();

const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const selo = computed(() => SELOS[props.estado]);
// Conferindo a saúde não é problema: o selo fica neutro e não há cartão. "Pronto para o site" só tem o que dizer pelo
// aviso: sem ele (a parte aberta já é a do código), fica só o selo, sem cartão vazio. "Com alerta" também (#3763): quem
// só vê, dentro da parte Depois de 24 horas, lê o alerta na própria parte.
const SO_PELO_AVISO = [ESTADOS.PRONTO_PARA_O_SITE, ESTADOS.COM_ALERTA];
const comProblema = computed(() => {
  if ([ESTADOS.FUNCIONANDO, ESTADOS.CONFERINDO_SAUDE].includes(props.estado))
    return false;
  return !SO_PELO_AVISO.includes(props.estado) || Boolean(props.aviso);
});

// O cartão recebe tudo o que o topo recebe, menos o que é só do topo.
const doCartao = computed(() => {
  const { enxuto, conexaoResponde, ...resto } = props;
  return resto;
});

// #4147: quem veio do agente para o canal voltar a funcionar volta a ele por aqui; resolvido, é o botão principal.
const voltaAoAgente = useVoltaDeQuemVeioDoAgente();
// Os mesmos dois botões estão no "Pronto" da conexão: aqui não se repetem.
const semAcao = computed(
  () => Boolean(voltaAoAgente) && props.conexaoResponde && !comProblema.value
);
const listaDeCanais = computed(
  () =>
    voltaAoAgente?.rota ?? {
      name: 'settings_inbox_list',
      params: { accountId: route.params.accountId },
    }
);
const conversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
</script>

<template>
  <!-- #3850: no computador, nas partes, o cartão do problema fica a gap-6 da faixa, como o menu da coluna da esquerda. -->
  <div
    class="flex flex-col"
    :class="enxuto ? 'gap-4 lg:gap-6' : 'gap-4'"
    data-topo-do-canal
  >
    <template v-if="enxuto">
      <div
        class="flex items-center gap-3 py-3 ps-2 pe-3 text-white shadow-sm rounded-2xl bg-n-heroi ring-1 ring-inset ring-white/10 dark:bg-n-heroi-escuro sm:gap-4 sm:pe-4 lg:ps-4 lg:min-h-20"
        data-topo-enxuto
      >
        <!-- No computador o voltar fica em cima do menu das partes; aqui, só no celular e no tablet. -->
        <router-link
          :to="listaDeCanais"
          data-voltar
          :aria-label="
            voltaAoAgente?.rotulo ?? $t('CANAIS_DE_ATENDIMENTO.CANAL.VOLTAR')
          "
          :title="
            voltaAoAgente?.rotulo ?? $t('CANAIS_DE_ATENDIMENTO.CANAL.VOLTAR')
          "
          class="grid shrink-0 transition rounded-xl size-11 place-items-center text-white/80 hover:text-white hover:bg-white/10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white lg:hidden"
        >
          <span
            class="i-lucide-arrow-left size-5 rtl:rotate-180"
            aria-hidden="true"
          />
        </router-link>
        <LogoDoCanal :caixa="caixa" no-escuro pequeno />
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <h1
            data-titulo-da-tela
            tabindex="-1"
            class="m-0 text-base font-semibold leading-snug text-white truncate outline-none sm:text-lg"
          >
            {{ exibicao.nome }}
          </h1>
          <p
            class="flex items-center min-w-0 m-0 text-sm gap-x-3 text-white/75"
          >
            <span
              class="inline-flex items-center gap-1.5 shrink-0 font-semibold text-white"
              :data-selo="estado"
            >
              <span
                class="rounded-full size-2 ring-2 ring-white/20"
                :class="selo.ponto"
                aria-hidden="true"
              />
              {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
            </span>
            <bdi
              v-if="exibicao.endereco"
              dir="auto"
              class="hidden min-w-0 truncate select-text sm:block"
              data-endereco
            >
              <NumeroComBandeira :texto="exibicao.endereco" />
            </bdi>
          </p>
        </div>
        <router-link
          :to="conversas"
          data-ver-conversas
          :aria-label="
            $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS')
          "
          class="inline-flex items-center justify-center gap-2 text-sm font-semibold text-white transition shrink-0 min-h-11 min-w-11 rounded-xl bg-white/10 ring-1 ring-inset ring-white/25 hover:bg-white/15 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white sm:px-4"
        >
          <span class="i-lucide-message-square size-4" aria-hidden="true" />
          <span class="hidden sm:inline" aria-hidden="true">
            {{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS') }}
          </span>
        </router-link>
      </div>
      <CartaoDoProblema
        v-if="comProblema"
        v-bind="doCartao"
        solto
        @resolver="emit('resolver', $event)"
        @aviso="emit('aviso')"
      />
    </template>
    <template v-else>
      <router-link
        :to="listaDeCanais"
        data-voltar
        class="inline-flex items-center self-start gap-2 px-1 -mx-1 text-sm font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 lg:hidden"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ voltaAoAgente?.rotulo ?? $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
      </router-link>

      <CanaisHeroi
        :frase="exibicao.nome"
        :rotulo="tipo"
        compacto
        :canto-reservado="comProblema"
      >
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
        <template v-if="!semAcao" #acao>
          <router-link
            v-if="voltaAoAgente && !comProblema"
            :to="voltaAoAgente.rota"
            data-voltar-ao-agente
            class="inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold transition bg-white min-h-11 rounded-xl text-n-heroi w-full sm:w-auto hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
          >
            {{ voltaAoAgente.rotulo }}
          </router-link>
          <!-- #3683: com problema, no celular, "Ver as conversas" vira o atalho "Conversas" no canto do topo: o passo que
               resolve é a única ação grande. -->
          <router-link
            :to="conversas"
            data-ver-conversas
            :aria-label="
              comProblema
                ? $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS')
                : undefined
            "
            class="inline-flex items-center justify-center gap-2 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-white/10 ring-1 ring-inset ring-white/25 hover:bg-white/15 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            :class="[
              comProblema
                ? 'absolute top-0.5 end-0 px-3 sm:static sm:px-4'
                : 'px-4',
              { 'w-full sm:w-auto': voltaAoAgente && !comProblema },
            ]"
          >
            <span class="i-lucide-message-square size-4" aria-hidden="true" />
            <!-- #3850: no celular, o canto diz "Conversas" escrito: o ícone sozinho não dizia para onde leva. -->
            <span v-if="comProblema" class="sm:hidden" aria-hidden="true">
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.CONVERSAS_CURTO') }}
            </span>
            <span
              :class="{ 'hidden sm:inline': comProblema }"
              :aria-hidden="comProblema ? 'true' : undefined"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS') }}
            </span>
          </router-link>
        </template>
        <template v-if="comProblema" #destaque>
          <CartaoDoProblema
            v-bind="doCartao"
            @resolver="emit('resolver', $event)"
            @aviso="emit('aviso')"
          />
        </template>
      </CanaisHeroi>
    </template>
  </div>
</template>
