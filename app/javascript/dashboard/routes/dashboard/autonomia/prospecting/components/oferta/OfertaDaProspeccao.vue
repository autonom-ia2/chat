<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import AutonomiaProspectingAPI from 'dashboard/api/autonomiaProspecting';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import FaleComAGente from '../../../insurance/components/plano/FaleComAGente.vue';
import { precoDoPlano } from '../../../agentes/utils/planoDoContratado';
import { inicioDaProspeccao, prospeccaoAbre } from '../../prospeccaoAbre';

// #3912 PR 2 — a oferta da Prospecção, no desenho da oferta da Cotação (OfertaDaCotacao.vue), para quem administra a
// conta que ainda não tem a Prospecção (decisões 1 e 5). O preço e os dias vêm do servidor (o da instalação de agora).
// "Quero testar grátis" grava o plano (os dias contam de agora), lê a conta de novo e leva ao começo da Prospecção.
// Caminhos tristes: o preço não veio (a oferta mostra "Tentar de novo" no lugar do botão, sem prometer número); o
// começo falhou (nada foi gravado: a mensagem diz isso e o botão continua; na segunda vez, "Fale com a gente"); a
// resposta veio e a conta não releu (o plano está gravado: no lugar do começar, "Abrir a Prospecção" recarrega).
// Na segunda falha (ao ler o preço ou ao começar), "Fale com a gente" aparece logo abaixo, e o botão de tentar de novo
// fica em contorno. Quando um botão troca por outro, o foco vai para o novo, para o teclado não voltar ao topo.
// O começo leva o preço e os dias mostrados: se mudaram (409), a tela mostra os novos e pede outro toque. Sem resposta
// do servidor (a rede caiu no meio), não dá para dizer que nada mudou: a tela relê a conta e, se o teste começou, abre a
// Prospecção. A oferta que sumiu (404: começou em outra aba, ou foi desligada) também relê a conta e segue.
// Com o preço em 0, a oferta não fala em pagar: diz que é grátis enquanto estiver assim.
const { t, locale } = useI18n();
const store = useStore();
const router = useRouter();
const { accountId, currentAccount, isCloudFeatureEnabled } = useAccount();
const O = 'PROSPECCAO_OFERTA';

const preco = ref(null);
const lendo = ref(true);
const naoLeu = ref(false);
const comecando = ref(false);
const falhou = ref(false);
const motivo = ref('');
// Na segunda falha seguida, a frase muda e aponta o "Fale com a gente": tocar de novo no mesmo botão não é caminho.
const falhasAoComecar = ref(0);
const erro = computed(
  () =>
    motivo.value ||
    t(`${O}.${falhasAoComecar.value > 1 ? 'ERRO_DE_NOVO' : 'ERRO_COMECAR'}`)
);
const comecou = ref(false);
const falhasAoLer = ref(0);
const ajudaNoHeroi = computed(() => falhasAoComecar.value > 1);

const botaoComecar = ref(null);
const botaoAbrir = ref(null);
const botaoTentar = ref(null);
const focar = botao => nextTick(() => botao.value?.$el?.focus());

// A resposta que chega depois de a pessoa sair da página não a leva de volta.
let naPagina = true;
onBeforeUnmount(() => {
  naPagina = false;
});

// Quem vê a oferta administra a conta: pode buscar.
const irParaAProspeccao = () =>
  router.replace({
    name: inicioDaProspeccao({
      novaOn: isCloudFeatureEnabled(FEATURE_FLAGS.PROSPECCAO_NOVA),
      podeBuscar: true,
    }),
    params: { accountId: accountId.value },
  });

// -> true quando a conta relida já abre a Prospecção (e a página foi para ela). A leitura da conta não avisa quando
// falha: o que diz se deu certo é a conta abrir.
const abriuNaConta = async () => {
  try {
    await store.dispatch('accounts/get');
  } catch {
    // Cai na conferência abaixo.
  }
  if (!naPagina || !prospeccaoAbre(currentAccount.value)) return false;
  await irParaAProspeccao();
  return true;
};

const ler = async () => {
  const deNovo = falhasAoLer.value > 0;
  lendo.value = true;
  naoLeu.value = false;
  try {
    const { data } = await AutonomiaProspectingAPI.oferta();
    preco.value = data.payload;
  } catch (e) {
    if (e?.response?.status === 404) {
      if (await abriuNaConta()) return;
      // A oferta foi desligada com a página aberta: a pessoa sabe por que voltou ao início.
      if (naPagina) useAlert(t(`${O}.SAIU`));
      if (naPagina)
        router.replace({
          name: 'home',
          params: { accountId: accountId.value },
        });
      return;
    }
    naoLeu.value = true;
    falhasAoLer.value += 1;
  } finally {
    lendo.value = false;
  }
  if (deNovo) focar(naoLeu.value ? botaoTentar : botaoComecar);
};
onMounted(ler);

const dias = computed(() => preco.value?.dias_gratis || 0);
const valor = computed(() =>
  preco.value ? precoDoPlano(preco.value, locale.value) : ''
);
const zero = computed(() => preco.value?.preco_mensal_centavos === 0);

// O preço mudou com a página aberta (409): não é falha. Um aviso neutro diz o número novo e pede outro toque.
const mudou = ref(false);

const recusou = async e => {
  const dados = e?.response?.data;
  if (dados?.error === 'oferta_mudou' && dados.payload) {
    preco.value = dados.payload;
    mudou.value = true;
    comecando.value = false;
    focar(botaoComecar);
    return;
  }
  if (!e?.response) {
    // Sem resposta: o plano pode ter sido gravado.
    if (await abriuNaConta()) return;
    motivo.value = t(`${O}.ERRO_SEM_RESPOSTA`);
    falhasAoComecar.value += 1;
  } else {
    // Só a recusa de quem não administra tem frase para a pessoa (#3849); o resto fica com a nossa.
    motivo.value =
      dados?.error === 'somente_administrador' ? dados.message || '' : '';
    falhasAoComecar.value += 1;
  }
  falhou.value = true;
  comecando.value = false;
};

const comecar = async () => {
  if (comecando.value) return;
  comecando.value = true;
  falhou.value = false;
  mudou.value = false;
  try {
    await AutonomiaProspectingAPI.comecarOferta({
      dias_gratis: preco.value?.dias_gratis,
      preco_mensal_centavos: preco.value?.preco_mensal_centavos,
    });
  } catch (e) {
    await recusou(e);
    return;
  }
  // Abrindo, vai para ela; não abrindo, o botão vira "Abrir a Prospecção", que recarrega.
  if (await abriuNaConta()) return;
  comecou.value = true;
  comecando.value = false;
  focar(botaoAbrir);
};
const recarregar = () => window.location.reload();

const PASSOS = ['UM', 'DOIS', 'TRES'];
</script>

<template>
  <div
    data-oferta-da-prospeccao
    class="w-full h-full overflow-y-auto bg-n-background"
  >
    <div class="flex flex-col w-full max-w-6xl gap-6 px-4 py-6 mx-auto md:px-6">
      <CanaisHeroi :rotulo="t(`${O}.CONTEXTO`)" :frase="t(`${O}.TITULO`)">
        <template #logo>
          <span class="i-lucide-search size-4" aria-hidden="true" />
        </template>
        <template #apoio>
          <p class="m-0 !text-base max-w-3xl">{{ t(`${O}.TEXTO`) }}</p>
        </template>
        <template #destaque>
          <div class="flex flex-col items-start gap-3">
            <p
              v-if="lendo"
              role="status"
              class="flex items-center gap-2 m-0 text-base min-h-12 text-white/80"
            >
              <span
                class="i-lucide-loader-circle size-4 animate-spin"
                aria-hidden="true"
              />
              {{ t(`${O}.LENDO`) }}
            </p>
            <template v-else-if="naoLeu">
              <p role="alert" class="m-0 text-base text-white">
                {{
                  t(`${O}.${falhasAoLer > 1 ? 'NAO_LEU_DE_NOVO' : 'NAO_LEU'}`)
                }}
              </p>
              <AgenteBotao
                ref="botaoTentar"
                data-oferta-tentar
                :variante="falhasAoLer > 1 ? 'contorno-branco' : 'branco'"
                tamanho="lg"
                icone="i-lucide-rotate-cw"
                @click="ler"
              >
                {{ t(`${O}.TENTAR`) }}
              </AgenteBotao>
              <FaleComAGente
                v-if="falhasAoLer > 1"
                data-oferta-ajuda
                motivo="prospeccao"
                no-escuro
              />
            </template>
            <template v-else-if="comecou">
              <p
                data-oferta-recarregar-texto
                role="status"
                class="m-0 text-base text-white"
              >
                {{
                  zero
                    ? t(`${O}.PRONTO_ZERO`)
                    : t(`${O}.PRONTO`, { dias }, dias)
                }}
              </p>
              <AgenteBotao
                ref="botaoAbrir"
                data-oferta-recarregar
                variante="branco"
                tamanho="lg"
                icone="i-lucide-arrow-right"
                @click="recarregar"
              >
                {{ t(`${O}.ABRIR`) }}
              </AgenteBotao>
            </template>
            <template v-else>
              <AgenteBotao
                ref="botaoComecar"
                data-oferta-comecar
                :variante="ajudaNoHeroi ? 'contorno-branco' : 'branco'"
                tamanho="lg"
                icone="i-lucide-gift"
                :carregando="comecando"
                :rotulo-carregando="t(`${O}.COMECANDO`)"
                @click="comecar"
              >
                {{ t(`${O}.BOTAO`) }}
              </AgenteBotao>
              <p
                v-if="mudou"
                data-oferta-mudou
                role="status"
                class="px-3 py-2 m-0 text-base text-white rounded-lg bg-white/10 ring-1 ring-inset ring-white/30"
              >
                {{
                  zero
                    ? t(`${O}.OFERTA_MUDOU_ZERO`)
                    : t(`${O}.OFERTA_MUDOU`, { dias, preco: valor }, dias)
                }}
              </p>
              <p
                v-if="falhou"
                data-oferta-erro
                role="alert"
                class="px-3 py-2 m-0 text-base rounded-lg bg-white dark:bg-n-ruby-3 text-n-ruby-11"
              >
                {{ erro }}
              </p>
              <FaleComAGente
                v-if="ajudaNoHeroi"
                data-oferta-ajuda
                motivo="prospeccao"
                no-escuro
              />
              <p
                v-if="!mudou"
                data-oferta-preco
                class="m-0 text-base text-white/90"
              >
                {{
                  zero
                    ? t(`${O}.LINHA_PRECO_ZERO`)
                    : t(`${O}.LINHA_PRECO`, { dias, preco: valor }, dias)
                }}
              </p>
            </template>
          </div>
        </template>
      </CanaisHeroi>

      <section
        class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
        :aria-label="t(`${O}.COMO.TITULO`)"
      >
        <div class="flex flex-col gap-1">
          <h2 class="m-0 text-lg font-semibold text-n-slate-12">
            {{ t(`${O}.COMO.TITULO`) }}
          </h2>
          <p class="m-0 text-base text-n-slate-11">
            {{ t(`${O}.COMO.SUBTITULO`) }}
          </p>
        </div>
        <ol class="grid gap-3 p-0 m-0 list-none md:grid-cols-3">
          <li
            v-for="(passo, i) in PASSOS"
            :key="passo"
            class="flex flex-col gap-2 p-4 rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
          >
            <span
              class="flex items-center justify-center text-sm font-semibold rounded-full size-8 bg-n-blue-3 text-n-blue-11"
              aria-hidden="true"
            >
              {{ i + 1 }}
            </span>
            <strong class="text-base font-semibold text-n-slate-12">
              {{ t(`${O}.COMO.${passo}_TITULO`) }}
            </strong>
            <span class="text-base text-n-slate-11">
              {{ t(`${O}.COMO.${passo}_TEXTO`) }}
            </span>
          </li>
        </ol>
      </section>

      <div class="grid gap-6 md:grid-cols-5 md:items-start">
        <section
          class="flex flex-col gap-4 p-5 shadow-sm md:col-span-3 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
        >
          <h2 class="m-0 text-lg font-semibold text-n-slate-12">
            {{ t(`${O}.PRECO.TITULO`) }}
          </h2>
          <ul class="flex flex-col gap-4 p-0 m-0 list-none">
            <li v-if="!zero" class="flex gap-3">
              <span
                class="flex items-center justify-center rounded-lg size-9 shrink-0 bg-n-alpha-2 text-n-slate-11"
                aria-hidden="true"
              >
                <span class="i-lucide-gift size-4" />
              </span>
              <span class="flex flex-col gap-0.5">
                <strong class="text-base font-semibold text-n-slate-12">
                  {{
                    preco
                      ? t(`${O}.PRECO.GRATIS_TITULO`, { dias }, dias)
                      : t(`${O}.PRECO.GRATIS_SEM_NUMERO`)
                  }}
                </strong>
                <span class="text-base text-n-slate-11">{{
                  t(`${O}.PRECO.${comecou ? 'GRATIS_COMECOU' : 'GRATIS_TEXTO'}`)
                }}</span>
              </span>
            </li>
            <li class="flex gap-3">
              <span
                class="flex items-center justify-center rounded-lg size-9 shrink-0 bg-n-alpha-2 text-n-slate-11"
                aria-hidden="true"
              >
                <span class="i-lucide-circle-check size-4" />
              </span>
              <span class="flex flex-col gap-0.5">
                <strong class="text-base font-semibold text-n-slate-12">{{
                  t(`${O}.PRECO.DECIDE_TITULO`)
                }}</strong>
                <span class="text-base text-n-slate-11">{{
                  t(`${O}.PRECO.${zero ? 'DECIDE_ZERO' : 'DECIDE_TEXTO'}`)
                }}</span>
              </span>
            </li>
            <li class="flex gap-3">
              <span
                class="flex items-center justify-center rounded-lg size-9 shrink-0 bg-n-alpha-2 text-n-slate-11"
                aria-hidden="true"
              >
                <span class="i-lucide-tag size-4" />
              </span>
              <span class="flex flex-col gap-0.5">
                <strong class="text-base font-semibold text-n-slate-12">
                  {{
                    zero
                      ? t(`${O}.PRECO.DEPOIS_ZERO`)
                      : preco
                        ? t(`${O}.PRECO.DEPOIS_TITULO`, { preco: valor })
                        : t(`${O}.PRECO.DEPOIS_SEM_NUMERO`)
                  }}
                </strong>
                <span v-if="preco && !zero" class="text-base text-n-slate-11">{{
                  t(`${O}.PRECO.DEPOIS_TEXTO`)
                }}</span>
              </span>
            </li>
          </ul>
        </section>

        <section
          class="flex flex-col gap-4 p-5 shadow-sm md:col-span-2 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
        >
          <div class="flex flex-col gap-1">
            <h2 class="m-0 text-lg font-semibold text-n-slate-12">
              {{ t(`${O}.DUVIDA.TITULO`) }}
            </h2>
            <p class="m-0 text-base text-n-slate-11">
              {{ t(`${O}.DUVIDA.TEXTO`) }}
            </p>
          </div>
          <FaleComAGente motivo="prospeccao" />
        </section>
      </div>
    </div>
  </div>
</template>
