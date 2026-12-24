<script setup>
// #3649 — Configurações > Canais de atendimento > Adicionar canal, no desenho da lista de Canais (#3614): o topo escuro
// pergunta por onde os clientes vão falar e sugere, em "Comece por aqui", o canal que falta à conta. Embaixo, o WhatsApp
// em dois cartões (do celular e oficial, com o que muda entre eles), os quatro canais de todo dia e os outros, recolhidos.
// Cada cartão leva ao formulário de sempre daquele canal (`settings_inboxes_page_channel`).
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import CanaisHeroi from '../CanaisHeroi.vue';
import LogoDoCanal from '../LogoDoCanal.vue';
import { DESTAQUE_DO_CANAL } from './destaqueDoCanal';
import CartaoDeEscolha from './CartaoDeEscolha.vue';
import AvisoDoEndereco from './AvisoDoEndereco.vue';
import { GRUPOS, canalQueFalta, catalogoDeCanais } from './catalogoDeCanais';
import { abrirEmail } from './abrirEmail';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const {
  accountId,
  currentAccount,
  isOnChatwootCloud,
  isCloudFeatureEnabled,
  isMetaInboxCreationDisabled,
} = useAccount();

const caixas = useMapGetter('inboxes/getInboxes');
const globalConfig = useMapGetter('globalConfig/get');
const currentUser = useMapGetter('getCurrentUser');
const agentes = useMapGetter('agents/getAgents');
const store = useStore();

const config = window.chatwootConfig || {};
const catalogo = computed(() =>
  catalogoDeCanais({
    funcoes: currentAccount.value?.features || {},
    config,
    nomeDaApi: globalConfig.value?.apiChannelName,
  })
);
const doGrupo = grupo => catalogo.value.filter(canal => canal.grupo === grupo);
const whatsapp = computed(() => doGrupo(GRUPOS.WHATSAPP));
const principais = computed(() => doGrupo(GRUPOS.PRINCIPAIS));
const outros = computed(() => doGrupo(GRUPOS.OUTROS));
// #4147: quem veio do agente para conectar o WhatsApp volta a ele pelo link do topo, e a sugestão é o do celular.
const voltaAoAgente = useVoltaDeQuemVeioDoAgente();
const sugestao = computed(() =>
  voltaAoAgente
    ? catalogo.value.find(canal => canal.id === 'whatsapp_api')
    : canalQueFalta(caixas.value, catalogo.value)
);

// O WhatsApp oficial entra pelo Facebook (cadastro incorporado) só onde a instalação tem o aplicativo do WhatsApp e a
// Meta não bloqueou a criação de canais; nas outras, o formulário pede os dados da Meta à mão. As mesmas condições do
// `channels/Whatsapp.vue`, que manda o bloqueio para `whatsapp_manual`.
const entraPeloFacebook = computed(
  () =>
    !!config.whatsappAppId &&
    config.whatsappAppId !== 'none' &&
    !isMetaInboxCreationDisabled.value &&
    (!isOnChatwootCloud.value ||
      isCloudFeatureEnabled(FEATURE_FLAGS.WHATSAPP_EMBEDDED_SIGNUP_FLOW))
);
const ehOficial = canal => canal.id === 'whatsapp';

const destino = canal => ({
  name: 'settings_inboxes_page_channel',
  params: { accountId: accountId.value, sub_page: canal.chave },
  query:
    ehOficial(canal) && isMetaInboxCreationDisabled.value
      ? { provider: 'whatsapp_manual' }
      : canal.query,
});

const rotuloDoBotao = canal =>
  ehOficial(canal) && !entraPeloFacebook.value
    ? t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.WHATSAPP.BOTAO_SEM_FACEBOOK')
    : t(
        `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.${canal.id.toUpperCase()}.BOTAO`
      );

// O WhatsApp oficial tem outras duas portas, para quem já tem conta: a Cloud API com o token à mão e a Twilio. Saem da
// tela que perguntava "Meta ou Twilio" direto para o formulário certo. Sem o Facebook (sem o aplicativo ou com a criação
// pela Meta bloqueada), o botão principal já é o cadastro à mão, e sobra só a Twilio.
const outroJeitoAberto = ref(false);
const outrasFormasDoOficial = computed(() => {
  const formas = [{ id: 'TWILIO', provider: 'twilio' }];
  if (entraPeloFacebook.value)
    formas.unshift({ id: 'CLOUD', provider: 'whatsapp_manual' });
  return formas.map(forma => ({
    ...forma,
    destino: {
      name: 'settings_inboxes_page_channel',
      params: { accountId: accountId.value, sub_page: 'whatsapp' },
      query: { provider: forma.provider },
    },
  }));
});

const outrosAbertos = ref(false);

// A volta do login do e-mail (Gmail, Outlook) com erro chega aqui com ?oauth_error. O parâmetro fica no endereço: a
// página de fora troca o componente quando o endereço muda (a chave é o fullPath), e o aviso sumiria junto com ele.
// `access_denied` e o AADSTS65004 da Microsoft são a pessoa que saiu no meio ou recusou a permissão. Os códigos de
// configuração do aplicativo (lista abaixo) são do lado de lá: tentar de novo falha igual, e a saída é pedir ajuda à
// equipe. O resto (`token_exchange_failed`, `missing_code`, senha errada, verificação em duas etapas…) é de passagem:
// entrar de novo costuma resolver.
const CANCELAMENTOS = ['access_denied', 'AADSTS65004'];
const RECUSAS_DO_APLICATIVO = [
  'invalid_client',
  'unauthorized_client',
  'AADSTS50011', // endereço de volta não cadastrado no aplicativo
  'AADSTS50194', // aplicativo de um locatário só, no endereço /common
  'AADSTS700016', // aplicativo não encontrado no locatário
  'AADSTS7000215', // segredo do aplicativo inválido
  'AADSTS7000222', // segredo do aplicativo vencido
  'AADSTS90002', // locatário não encontrado
];
// #3793: o e-mail já é uma caixa da conta, e trocar a entrada dela pede o administrador. Entrar de novo falharia igual:
// o aviso diz a quem pedir.
const SO_O_ADMINISTRADOR = ['sem_permissao_para_trocar'];
const codigoDoErro = computed(() => String(route.query.oauth_error || ''));
const erroDeLogin = computed(() => {
  const codigo = codigoDoErro.value;
  if (!codigo) return '';
  if (CANCELAMENTOS.includes(codigo)) return 'CANCELADO';
  if (SO_O_ADMINISTRADOR.includes(codigo)) return 'SO_O_ADMINISTRADOR';
  if (RECUSAS_DO_APLICATIVO.includes(codigo)) return 'RECUSADO';
  return 'FALHOU';
});
const emailDeNovo = computed(() => catalogo.value.find(c => c.id === 'email'));

// O nome de quem administra, quando é uma pessoa só; com mais de uma, ou antes de a lista chegar, "quem administra".
const quemAdministra = computed(() => {
  const admins = (agentes.value || []).filter(
    agente => agente.role === 'administrator'
  );
  const nome =
    admins.length === 1 && (admins[0].available_name || admins[0].name);
  return (
    nome ||
    t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.SO_O_ADMINISTRADOR.QUEM')
  );
});
// A caixa deste e-mail, quando o servidor diz qual é: o botão leva direto a ela.
const caixaDoErro = computed(() => Number(route.query.caixa) || null);
const destinoDoAdministrador = computed(() =>
  caixaDoErro.value
    ? {
        name: 'settings_inbox_show',
        params: { accountId: accountId.value, inboxId: caixaDoErro.value },
      }
    : { name: 'settings_inbox_list', params: { accountId: accountId.value } }
);
// O aviso espera a lista chegar: trocar o nome dentro do alerta faria o leitor de tela ler tudo duas vezes.
const buscandoQuemAdministra = ref(false);
onMounted(() => {
  if (erroDeLogin.value !== 'SO_O_ADMINISTRADOR' || agentes.value?.length)
    return;
  buscandoQuemAdministra.value = true;
  Promise.resolve(store.dispatch('agents/get')).finally(() => {
    buscandoQuemAdministra.value = false;
  });
});

// Canal não liberado, ou e-mail que a Microsoft/Google recusou: o pedido vai por e-mail à equipe, com a conta e o canal
// escritos. Sem o endereço na instalação, a Central de Ajuda.
const enderecoDaEquipe = computed(
  () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
);
const pedidos = ref([]);
const pedirAjuda = canal => {
  if (!enderecoDaEquipe.value) {
    router.push({
      name: 'central_de_ajuda',
      params: { accountId: accountId.value },
    });
    return;
  }
  const nomeDoCanal =
    canal.titulo ||
    t(
      `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.${canal.id.toUpperCase()}.TITULO`
    );
  const assunto = t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.AJUDA.ASSUNTO', {
    canal: nomeDoCanal,
    conta: accountId.value,
  });
  const corpo = t(
    canal.liberado
      ? 'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.AJUDA.CORPO_LOGIN'
      : 'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.AJUDA.CORPO_LIBERAR',
    {
      canal: nomeDoCanal,
      nome: currentAccount.value?.name || '',
      conta: accountId.value,
      codigo: codigoDoErro.value,
      quem: currentUser.value?.available_name || currentUser.value?.name || '',
    }
  );
  abrirEmail(
    `mailto:${enderecoDaEquipe.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`
  );
  if (!pedidos.value.includes(canal.id)) pedidos.value.push(canal.id);
};
const enderecoDaAjuda = canal =>
  pedidos.value.includes(canal.id) ? enderecoDaEquipe.value : '';

// Recolhidos, os outros canais não aparecem: o Guia aponta primeiro o botão que os mostra.
const destaquesDosOutros = computed(() =>
  outros.value
    .map(canal => DESTAQUE_DO_CANAL[canal.chave])
    .filter(Boolean)
    .join(' ')
);
</script>

<template>
  <!-- A mesma largura da lista de Canais (SettingsWrapper max-w-5xl + o respiro da página dela): o topo não muda de tamanho
       ao passar de uma tela para a outra. -->
  <div
    data-adicionar-canal
    class="flex flex-col w-full max-w-5xl gap-10 px-2 pt-2 pb-16 mx-auto sm:px-7 md:px-10"
  >
    <div class="flex flex-col gap-4">
      <router-link
        :to="
          voltaAoAgente?.rota ?? {
            name: 'settings_inbox_list',
            params: { accountId },
          }
        "
        data-voltar
        class="inline-flex items-center self-start gap-1.5 px-1 text-sm font-medium rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{
          voltaAoAgente?.rotulo ?? $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.VOLTAR')
        }}
      </router-link>

      <CanaisHeroi
        :frase="$t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.FRASE')"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ROTULO')"
      >
        <template #apoio>
          <p class="m-0">{{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.APOIO') }}</p>
        </template>
        <template v-if="erroDeLogin" #destaque>
          <!-- Enquanto a lista de pessoas chega, o lugar do aviso fica reservado: a sugestão de canal não aparece. -->
          <div
            v-if="buscandoQuemAdministra"
            class="min-h-24"
            aria-hidden="true"
          />
          <div
            v-else
            data-erro-de-login
            :data-erro="erroDeLogin"
            class="flex flex-col gap-4 p-4 rounded-2xl bg-white/[0.06] ring-1 ring-inset ring-n-ruby-8 sm:flex-row sm:p-5"
            :class="
              enderecoDaAjuda(emailDeNovo)
                ? 'sm:items-start'
                : 'sm:items-center'
            "
          >
            <div class="flex items-start flex-1 min-w-0 gap-4">
              <span
                class="grid bg-white shrink-0 place-items-center rounded-xl size-12 text-n-ruby-9"
                aria-hidden="true"
              >
                <span class="i-lucide-circle-alert size-6" />
              </span>
              <div class="flex flex-col min-w-0 gap-3">
                <div class="flex flex-col gap-0.5" role="alert">
                  <span
                    class="text-xs font-semibold text-n-ruby-6 dark:text-n-ruby-11"
                  >
                    {{
                      $t(
                        'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.ROTULO'
                      )
                    }}
                  </span>
                  <p class="m-0 text-base font-semibold text-white">
                    {{
                      $t(
                        `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.${erroDeLogin}.TITULO`
                      )
                    }}
                  </p>
                  <p class="m-0 text-sm text-white/75">
                    {{
                      $t(
                        `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.${erroDeLogin}.TEXTO`,
                        { quem: quemAdministra }
                      )
                    }}
                  </p>
                </div>
                <!-- Fora do alerta: o leitor de tela não relê o erro inteiro quando o aviso aparece. -->
                <AvisoDoEndereco
                  v-if="enderecoDaAjuda(emailDeNovo)"
                  :endereco="enderecoDaAjuda(emailDeNovo)"
                  no-escuro
                />
              </div>
            </div>
            <router-link
              v-if="
                !['RECUSADO', 'SO_O_ADMINISTRADOR'].includes(erroDeLogin) &&
                emailDeNovo.liberado
              "
              :to="destino(emailDeNovo)"
              data-entrar-de-novo
              class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi shrink-0 hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            >
              {{
                $t(
                  'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.ENTRAR_DE_NOVO'
                )
              }}
              <span
                class="i-lucide-arrow-right size-5 rtl:rotate-180"
                aria-hidden="true"
              />
            </router-link>
            <router-link
              v-else-if="erroDeLogin === 'SO_O_ADMINISTRADOR'"
              :to="destinoDoAdministrador"
              data-ver-caixa
              class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi shrink-0 hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            >
              {{
                $t(
                  caixaDoErro
                    ? 'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.VER_A_CAIXA'
                    : 'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.VER_MEUS_CANAIS'
                )
              }}
              <span
                class="i-lucide-arrow-right size-5 rtl:rotate-180"
                aria-hidden="true"
              />
            </router-link>
            <button
              v-else
              type="button"
              data-pedir-ajuda
              class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi shrink-0 hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
              @click="pedirAjuda(emailDeNovo)"
            >
              <span class="i-lucide-life-buoy size-5" aria-hidden="true" />
              {{
                $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ERRO_DE_LOGIN.PEDIR_AJUDA')
              }}
            </button>
          </div>
        </template>
        <template v-else-if="sugestao" #destaque>
          <div
            data-comece-por-aqui
            :data-sugestao="sugestao.id"
            class="flex flex-col gap-4 p-4 rounded-2xl bg-white/[0.06] ring-1 ring-inset ring-white/15 sm:flex-row sm:items-center sm:p-5"
          >
            <div class="flex items-start flex-1 min-w-0 gap-4">
              <LogoDoCanal
                :caixa="sugestao.caixa"
                :icone="sugestao.icone"
                no-escuro
              />
              <div class="flex flex-col min-w-0 gap-0.5">
                <span
                  class="text-xs font-semibold text-n-blue-6 dark:text-n-blue-11"
                >
                  {{ $t('CANAIS_DE_ATENDIMENTO.HEROI.COMECE') }}
                </span>
                <p class="m-0 text-base font-semibold text-white">
                  {{
                    sugestao.titulo ||
                    $t(
                      `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.${sugestao.id.toUpperCase()}.TITULO`
                    )
                  }}
                </p>
                <p class="m-0 text-sm text-white/75">
                  {{
                    voltaAoAgente
                      ? $t(
                          'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.COMECE.WHATSAPP_API.DO_AGENTE'
                        )
                      : $t(
                          `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.COMECE.${sugestao.id.toUpperCase()}.TEXTO`
                        )
                  }}
                </p>
              </div>
            </div>
            <router-link
              :to="destino(sugestao)"
              data-comece-ligar
              class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi shrink-0 hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            >
              {{ rotuloDoBotao(sugestao) }}
              <span
                class="i-lucide-arrow-right size-5 rtl:rotate-180"
                aria-hidden="true"
              />
            </router-link>
          </div>
        </template>
      </CanaisHeroi>
    </div>

    <section
      data-grupo="whatsapp"
      aria-labelledby="novo-canal-whatsapp"
      class="flex flex-col gap-5"
    >
      <div class="flex flex-col gap-1">
        <h2
          id="novo-canal-whatsapp"
          class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.WHATSAPP.TITULO') }}
        </h2>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.WHATSAPP.APOIO') }}
        </p>
      </div>
      <ul class="grid grid-cols-1 gap-4 p-0 m-0 list-none md:grid-cols-2">
        <CartaoDeEscolha
          v-for="canal in whatsapp"
          :key="canal.id"
          :canal="canal"
          :destino="destino(canal)"
          :rotulo-do-botao="rotuloDoBotao(canal)"
          :endereco-da-ajuda="enderecoDaAjuda(canal)"
          grande
          @pedir-para-liberar="pedirAjuda"
        >
          <template v-if="ehOficial(canal)" #alem>
            <div class="flex flex-col items-center">
              <button
                type="button"
                data-outro-jeito
                :aria-expanded="outroJeitoAberto"
                aria-controls="novo-canal-outro-jeito"
                class="inline-flex items-center gap-1.5 px-2 text-sm text-center rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
                @click="outroJeitoAberto = !outroJeitoAberto"
              >
                {{
                  entraPeloFacebook
                    ? $t(
                        'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.WHATSAPP.OUTRO_JEITO.ABRIR'
                      )
                    : $t(
                        'CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.WHATSAPP.OUTRO_JEITO.ABRIR_SO_TWILIO'
                      )
                }}
                <span
                  class="transition-transform i-lucide-chevron-down size-4 shrink-0"
                  :class="{ 'rotate-180': outroJeitoAberto }"
                  aria-hidden="true"
                />
              </button>
              <ul
                v-show="outroJeitoAberto"
                id="novo-canal-outro-jeito"
                class="flex flex-col w-full gap-2 p-0 m-0 mt-1 list-none"
              >
                <li
                  v-for="forma in outrasFormasDoOficial"
                  :key="forma.id"
                  class="flex-1"
                >
                  <router-link
                    :to="forma.destino"
                    :data-outra-forma="forma.provider"
                    class="flex items-center justify-center w-full gap-2 px-3 text-sm font-semibold text-center transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
                  >
                    {{
                      $t(
                        `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.WHATSAPP.OUTRO_JEITO.${forma.id}`
                      )
                    }}
                  </router-link>
                </li>
              </ul>
            </div>
          </template>
        </CartaoDeEscolha>
      </ul>
    </section>

    <section
      data-grupo="principais"
      aria-labelledby="novo-canal-principais"
      class="flex flex-col gap-5"
    >
      <div class="flex flex-col gap-1">
        <h2
          id="novo-canal-principais"
          class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.PRINCIPAIS.TITULO') }}
        </h2>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.PRINCIPAIS.APOIO') }}
        </p>
      </div>
      <ul
        class="grid grid-cols-1 gap-4 p-0 m-0 list-none sm:grid-cols-2 xl:grid-cols-4"
      >
        <CartaoDeEscolha
          v-for="canal in principais"
          :key="canal.id"
          :canal="canal"
          :destino="destino(canal)"
          :endereco-da-ajuda="enderecoDaAjuda(canal)"
          @pedir-para-liberar="pedirAjuda"
        />
      </ul>
    </section>

    <section data-grupo="outros" class="flex flex-col gap-5">
      <h2 class="m-0">
        <button
          type="button"
          data-outros-canais
          :data-guia-abre="destaquesDosOutros"
          :aria-expanded="outrosAbertos"
          aria-controls="novo-canal-outros"
          class="flex items-center w-full gap-4 p-4 text-start transition shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 hover:ring-n-slate-7 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 sm:px-5"
          @click="outrosAbertos = !outrosAbertos"
        >
          <span
            class="grid shrink-0 place-items-center rounded-xl size-12 bg-n-alpha-2 text-n-slate-11 ring-1 ring-inset ring-n-weak"
            aria-hidden="true"
          >
            <span class="i-lucide-layout-grid size-6" />
          </span>
          <span class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span class="text-base font-semibold text-n-slate-12">
              {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.OUTROS.TITULO') }}
            </span>
            <span class="text-sm font-normal text-n-slate-11">
              {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.OUTROS.RESUMO') }}
            </span>
          </span>
          <span
            class="inline-flex items-center gap-1.5 text-sm font-semibold shrink-0 text-n-blue-11"
          >
            <!-- No celular, só a seta: o texto espremia o resumo em quatro linhas. O leitor de tela continua lendo. -->
            <span class="max-sm:sr-only">
              {{
                outrosAbertos
                  ? $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.OUTROS.ESCONDER')
                  : $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.OUTROS.MOSTRAR')
              }}
            </span>
            <span
              class="transition-transform i-lucide-chevron-down size-5"
              :class="{ 'rotate-180': outrosAbertos }"
              aria-hidden="true"
            />
          </span>
        </button>
      </h2>
      <ul
        v-show="outrosAbertos"
        id="novo-canal-outros"
        class="grid grid-cols-1 gap-4 p-0 m-0 list-none sm:grid-cols-2 xl:grid-cols-4"
      >
        <CartaoDeEscolha
          v-for="canal in outros"
          :key="canal.id"
          :canal="canal"
          :destino="destino(canal)"
          :endereco-da-ajuda="enderecoDaAjuda(canal)"
          @pedir-para-liberar="pedirAjuda"
        />
      </ul>
    </section>
  </div>
</template>
