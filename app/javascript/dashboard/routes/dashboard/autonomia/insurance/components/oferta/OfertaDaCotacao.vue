<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import FaleComAGente from '../plano/FaleComAGente.vue';
import { precoDoPlano } from '../../../agentes/utils/planoDoContratado';
import { soAOferta } from '../../cotacaoAbre';

// #3719 PR 3c — a oferta do Agente de Cotação (r6/03), para quem administra a conta de seguros que ainda não tem a
// Cotação (decisões 2, 3, 9 e 10). O preço e os dias vêm do servidor (o da instalação de agora). "Quero testar grátis"
// grava o plano e abre a Cotação: a conta é lida de novo e a página troca a oferta pelas abas, na Conexão.
// Caminhos tristes: o preço não veio (a oferta mostra "Tentar de novo" no lugar do botão, sem prometer número); o
// começo falhou (nada foi gravado: a mensagem diz isso e o botão continua); a resposta veio e a conta não releu
// (o plano está gravado: no lugar do começar, "Abrir a Cotação" recarrega a página).
const { t, locale } = useI18n();
const store = useStore();
const { currentAccount } = useAccount();
const O = 'INSURANCE.OFERTA';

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

const ler = async () => {
  lendo.value = true;
  naoLeu.value = false;
  try {
    const { data } = await AutonomiaInsuranceAPI.oferta();
    preco.value = data.payload;
  } catch {
    naoLeu.value = true;
  } finally {
    lendo.value = false;
  }
};
onMounted(ler);

const dias = computed(() => preco.value?.dias_gratis || 0);
const valor = computed(() =>
  preco.value ? precoDoPlano(preco.value, locale.value) : ''
);

const comecar = async () => {
  if (comecando.value) return;
  comecando.value = true;
  falhou.value = false;
  try {
    await AutonomiaInsuranceAPI.comecarOferta();
  } catch (e) {
    motivo.value = e?.response?.data?.message || '';
    falhasAoComecar.value += 1;
    falhou.value = true;
    comecando.value = false;
    return;
  }
  // A leitura da conta não avisa quando falha: o que diz se deu certo é a conta já abrir a página. Abrindo, a página
  // troca a oferta pelas abas; não abrindo, o botão vira "Abrir a Cotação", que recarrega.
  try {
    await store.dispatch('accounts/get');
  } catch {
    // Cai na conferência abaixo.
  }
  comecou.value = soAOferta(currentAccount.value);
  comecando.value = false;
};
const recarregar = () => window.location.reload();

const PASSOS = ['UM', 'DOIS', 'TRES'];
</script>

<template>
  <div
    data-oferta-da-cotacao
    class="w-full h-full overflow-y-auto bg-n-background"
  >
    <div class="flex flex-col w-full max-w-6xl gap-6 px-4 py-6 mx-auto md:px-6">
      <CanaisHeroi :rotulo="t(`${O}.CONTEXTO`)" :frase="t(`${O}.TITULO`)">
        <template #logo>
          <img
            src="~dashboard/assets/images/cotacao/aggilizador-simbolo.png"
            alt=""
            class="object-contain p-0.5 bg-white rounded-lg size-7"
          />
        </template>
        <template #apoio>
          <p class="m-0 !text-base max-w-3xl">{{ t(`${O}.TEXTO`) }}</p>
        </template>
        <template #destaque>
          <div class="flex flex-col items-start gap-3">
            <p v-if="lendo" role="status" class="m-0 text-base text-white/80">
              {{ t(`${O}.LENDO`) }}
            </p>
            <template v-else-if="naoLeu">
              <p role="alert" class="m-0 text-base text-white">
                {{ t(`${O}.NAO_LEU`) }}
              </p>
              <AgenteBotao
                data-oferta-tentar
                variante="branco"
                tamanho="lg"
                icone="i-lucide-rotate-cw"
                @click="ler"
              >
                {{ t(`${O}.TENTAR`) }}
              </AgenteBotao>
            </template>
            <template v-else-if="comecou">
              <p
                data-oferta-recarregar-texto
                role="status"
                class="m-0 text-base text-white"
              >
                {{ t(`${O}.PRONTO`) }}
              </p>
              <AgenteBotao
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
                data-oferta-comecar
                variante="branco"
                tamanho="lg"
                icone="i-lucide-gift"
                :carregando="comecando"
                :rotulo-carregando="t(`${O}.COMECANDO`)"
                @click="comecar"
              >
                {{ t(`${O}.BOTAO`) }}
              </AgenteBotao>
              <p data-oferta-preco class="m-0 text-base text-white/90">
                {{ t(`${O}.LINHA_PRECO`, { dias, preco: valor }, dias) }}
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
                v-if="falhasAoComecar > 1"
                data-oferta-ajuda
                motivo="oferta"
                no-escuro
              />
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
            class="flex flex-col gap-2 p-4 rounded-xl ring-1 ring-inset ring-n-weak"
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

      <div class="grid gap-6 md:grid-cols-5">
        <section
          class="flex flex-col gap-4 p-5 shadow-sm md:col-span-3 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
        >
          <h2 class="m-0 text-lg font-semibold text-n-slate-12">
            {{ t(`${O}.PRECO.TITULO`) }}
          </h2>
          <ul class="flex flex-col gap-4 p-0 m-0 list-none">
            <li class="flex gap-3">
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
                  t(`${O}.PRECO.GRATIS_TEXTO`)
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
                  t(`${O}.PRECO.DECIDE_TEXTO`)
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
                    preco
                      ? t(`${O}.PRECO.DEPOIS_TITULO`, { preco: valor })
                      : t(`${O}.PRECO.DEPOIS_SEM_NUMERO`)
                  }}
                </strong>
                <span class="text-base text-n-slate-11">{{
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
              {{ t(`${O}.AGGILIZADOR.TITULO`) }}
            </h2>
            <p class="m-0 text-base text-n-slate-11">
              {{ t(`${O}.AGGILIZADOR.TEXTO`) }}
            </p>
          </div>
          <div class="flex flex-col gap-1 p-4 rounded-xl bg-n-alpha-1">
            <strong class="text-base font-semibold text-n-slate-12">{{
              t(`${O}.AGGILIZADOR.PERGUNTA`)
            }}</strong>
            <span class="text-base text-n-slate-11">{{
              t(`${O}.AGGILIZADOR.RESPOSTA`)
            }}</span>
          </div>
          <FaleComAGente motivo="oferta" />
        </section>
      </div>
    </div>
  </div>
</template>
