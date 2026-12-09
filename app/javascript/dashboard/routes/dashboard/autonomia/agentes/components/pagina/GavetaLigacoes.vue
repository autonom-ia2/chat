<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import EscolhaRadio from '../EscolhaRadio.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import { recusaDoServidor } from '../../composables/useDadosDoAtendimento';
import {
  MAX_SAUDACAO,
  MAX_TOQUES,
  MIN_TOQUES,
  SEGUNDOS_POR_TOQUE,
  regraParaEditar,
  toquesValidos,
  useCaminhosDasLigacoes,
  useSalvarLigacoes,
} from '../../composables/useLigacoesDoAgente';

// #3530 — a gaveta "Ligações de {nome}" (abre no "Alterar" e no "Ativar ligações" da linha). Grava em
// `config.calls`: inbound, answer { business_hours: never|now|after_rings, outside: never|now, rings }, greeting.
// - Primeira vez (sem regra gravada): tudo já vem marcado com o padrão, e o botão diz "Ativar ligações".
// - Caixa sem horário da equipe: uma regra só, "Quando tocar", que vale a qualquer hora.
// - Sem a chave da conta: dá para deixar tudo pronto; o administrador salva e vai direto colocar a chave (volta
//   sozinho para cá depois).
// - A voz não se escolhe aqui: sai de "Nome e jeito de falar" (config.voice). "Fazer ligações" entra com a etapa 5.
// Recusa do servidor ou falha de rede: o aviso no rodapé, com "Tentar de novo"; nada mudou.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  ligacoes: { type: Object, required: true },
});

const emit = defineEmits(['fechar']);

const { t } = useI18n();
const router = useRouter();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
const base = `ligacoes-${useId()}`;
const { podeColocarChave, podeEscolherQuemRecebe } = usePermissoesDaJornada();
const { colocarChave } = useCaminhosDasLigacoes();
const { salvando, salvar: gravar } = useSalvarLigacoes();

const inicial = regraParaEditar(props.ligacoes);
const primeiraVez = !props.ligacoes.regra;
const canal = props.ligacoes.canal?.nome || '';
const comHorario = !!props.ligacoes.canal?.com_horario;
const semChave = !props.ligacoes.chave_propria;

const atender = ref(inicial.inbound);
const noHorario = ref(inicial.answer.business_hours);
const fora = ref(inicial.answer.outside);
const toques = ref(toquesValidos(inicial.answer.rings));
// A saudação sugerida (só da primeira vez) diz o nome da empresa (a conta), não o da caixa ("WhatsApp Vendas Centro").
// Depois, vale o que está gravado, até vazio.
const { currentAccount } = useAccount();
const sugestao = () => {
  const empresa = currentAccount.value?.name;
  return empresa
    ? t(`${NS}.SAUDACAO_PADRAO`, { nome: props.nome, empresa })
    : t(`${NS}.SAUDACAO_SEM_EMPRESA`, { nome: props.nome });
};
const saudacao = ref(
  primeiraVez ? inicial.greeting || sugestao() : inicial.greeting
);
const falhou = ref(false);
const tituloDoErro = ref('');

const opcoesNoHorario = computed(() => [
  {
    valor: 'never',
    titulo: t(`${NS}.NEVER_TITULO`),
    texto: t(`${NS}.NEVER_TEXTO`),
  },
  {
    valor: 'now',
    titulo: t(`${NS}.NOW_TITULO`),
    texto: t(`${NS}.NOW_TEXTO`, { nome: props.nome }),
  },
  {
    valor: 'after_rings',
    titulo: t(`${NS}.AFTER_RINGS_TITULO`),
    texto: t(`${NS}.AFTER_RINGS_TEXTO`, {
      toques: toques.value,
      segundos: toques.value * SEGUNDOS_POR_TOQUE,
    }),
  },
]);
const opcoesFora = computed(() => [
  {
    valor: 'never',
    titulo: t(`${NS}.NEVER_TITULO`),
    texto: t(`${NS}.FORA_NEVER_TEXTO`),
  },
  {
    valor: 'now',
    titulo: t(`${NS}.NOW_TITULO`),
    texto: t(`${NS}.FORA_NOW_TEXTO`, { nome: props.nome }),
  },
]);

const voz = computed(() => {
  if (props.ligacoes.voz === 'masculina') return 'VOZ_MASCULINA';
  if (props.ligacoes.voz === 'feminina') return 'VOZ_FEMININA';
  return null;
});
const linkQuemRecebe = computed(
  () => router.resolve({ name: 'crm_handoff_settings_index' }).href
);

// Com o "Atender" em Não, não há o que ativar nem chave para ir buscar: só Salvar.
const vaiParaAChave = computed(
  () => semChave && podeColocarChave.value && atender.value
);
const rotuloSalvar = computed(() => {
  if (vaiParaAChave.value) return t(`${NS}.SALVAR_E_CHAVE`);
  return t(`${NS}.${primeiraVez && atender.value ? 'ATIVAR' : 'SALVAR'}`);
});
const avisoDeSalvo = () => {
  if (primeiraVez && atender.value) {
    // Sem a chave da conta (a equipe não pode colocá-la), ainda não atende: não dizer que já atende.
    if (semChave)
      return t(`${NS}.SALVO_ATIVADO_SEM_CHAVE`, { nome: props.nome });
    // Agente parado no topo da página: a regra está salva, mas a ligação ainda toca só para a equipe.
    if (props.ligacoes.atende === false)
      return t(`${NS}.SALVO_ATIVADO_AGENTE_PARADO`, { nome: props.nome });
    return t(`${NS}.SALVO_ATIVADO`, { nome: props.nome, canal });
  }
  return t(`${NS}.SALVO`, { nome: props.nome });
};

const regra = () => ({
  ...inicial,
  inbound: atender.value,
  answer: {
    // Caixa sem horário da equipe: vale só o `business_hours` (a qualquer hora); o `outside` fica como estava.
    business_hours: noHorario.value,
    outside: fora.value,
    rings: toques.value,
  },
  greeting: saudacao.value.trim(),
});

const salvar = async () => {
  if (salvando.value) return;
  falhou.value = false;
  try {
    await gravar(props.agente, regra());
    if (vaiParaAChave.value) {
      colocarChave(props.nome);
      return;
    }
    useAlert(avisoDeSalvo());
    emit('fechar');
  } catch (falha) {
    tituloDoErro.value = recusaDoServidor(falha)?.mensagem || t(`${NS}.ERRO`);
    falhou.value = true;
  }
};

const SWITCH =
  'relative inline-flex items-center h-7 transition rounded-full w-12 shrink-0';
const SWITCH_BOLA =
  'absolute bg-white rounded-full shadow size-5 transition-all';
const CONTADOR =
  'grid rounded-xl place-items-center size-11 bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 text-n-slate-12 hover:bg-n-slate-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-50';
</script>

<template>
  <AgenteGaveta :titulo="t(`${NS}.TITULO`, { nome })" @fechar="emit('fechar')">
    <div class="flex flex-col gap-6">
      <div
        v-if="semChave && atender"
        data-aviso-chave
        class="flex flex-col gap-2 p-4 text-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
      >
        <p class="flex items-start gap-2 m-0 font-semibold">
          <span
            class="i-lucide-key-round size-4 mt-0.5 shrink-0 text-n-amber-11"
            aria-hidden="true"
          />
          {{
            t(
              `AGENTS.JORNADA.PAGINA.LIGACOES.SEM_CHAVE.${podeColocarChave ? 'TITULO_ADMIN' : 'TITULO_EQUIPE'}`
            )
          }}
        </p>
        <p class="m-0 text-n-slate-11">
          {{
            t(`${NS}.${podeColocarChave ? 'SEM_CHAVE' : 'SEM_CHAVE_EQUIPE'}`, {
              nome,
            })
          }}
        </p>
      </div>

      <section class="flex flex-col gap-4" :aria-labelledby="`${base}-atender`">
        <div class="flex items-start gap-3">
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-atender`"
              class="m-0 text-base font-semibold text-n-slate-12"
            >
              {{ t(`${NS}.ATENDER`, { nome }) }}
            </h3>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(`${NS}.${atender ? 'ATENDER_TEXTO' : 'ATENDER_TEXTO_NAO'}`, {
                  nome,
                  canal,
                })
              }}
            </p>
          </div>
          <button
            type="button"
            role="switch"
            data-atender
            :aria-checked="atender ? 'true' : 'false'"
            :aria-labelledby="`${base}-atender`"
            class="inline-flex items-center gap-2 px-1 text-sm font-semibold rounded-xl min-h-11 shrink-0 text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="atender = !atender"
          >
            <span aria-hidden="true">
              {{ t(`${NS}.${atender ? 'SIM' : 'NAO'}`) }}
            </span>
            <span
              aria-hidden="true"
              :class="[SWITCH, atender ? 'bg-n-teal-9' : 'bg-n-slate-7']"
            >
              <span :class="[SWITCH_BOLA, atender ? 'start-6' : 'start-1']" />
            </span>
          </button>
        </div>

        <template v-if="atender">
          <div class="flex flex-col gap-2">
            <h4 class="m-0 text-sm font-semibold text-n-slate-12">
              {{ t(`${NS}.${comHorario ? 'NO_HORARIO' : 'QUANDO_TOCAR'}`) }}
            </h4>
            <p v-if="!comHorario" class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.SEM_HORARIO_NOTA`) }}
            </p>
            <EscolhaRadio
              v-model="noHorario"
              :rotulo="t(`${NS}.${comHorario ? 'NO_HORARIO' : 'QUANDO_TOCAR'}`)"
              :opcoes="opcoesNoHorario"
            >
              <template #depois-after_rings>
                <div
                  v-if="noHorario === 'after_rings'"
                  data-toques
                  class="flex items-center gap-3 ps-4"
                >
                  <span class="text-sm text-n-slate-12">
                    {{ t(`${NS}.QUANTOS_TOQUES`) }}
                  </span>
                  <button
                    type="button"
                    data-menos
                    :class="CONTADOR"
                    :disabled="toques <= MIN_TOQUES"
                    :aria-label="t(`${NS}.MENOS_UM`)"
                    @click="toques = toquesValidos(toques - 1)"
                  >
                    <span class="i-lucide-minus size-4" aria-hidden="true" />
                  </button>
                  <output
                    class="w-6 text-base font-semibold text-center tabular-nums text-n-slate-12"
                    aria-live="polite"
                  >
                    {{ toques }}
                  </output>
                  <button
                    type="button"
                    data-mais
                    :class="CONTADOR"
                    :disabled="toques >= MAX_TOQUES"
                    :aria-label="t(`${NS}.MAIS_UM`)"
                    @click="toques = toquesValidos(toques + 1)"
                  >
                    <span class="i-lucide-plus size-4" aria-hidden="true" />
                  </button>
                </div>
              </template>
            </EscolhaRadio>
          </div>
          <div v-if="comHorario" class="flex flex-col gap-2">
            <h4 class="m-0 text-sm font-semibold text-n-slate-12">
              {{ t(`${NS}.FORA`) }}
            </h4>
            <EscolhaRadio
              v-model="fora"
              :rotulo="t(`${NS}.FORA`)"
              :opcoes="opcoesFora"
            />
          </div>
        </template>
      </section>

      <template v-if="atender">
        <hr class="m-0 border-n-weak" />

        <section class="flex flex-col gap-2">
          <label
            :for="`${base}-saudacao`"
            class="text-base font-semibold text-n-slate-12"
          >
            {{ t(`${NS}.SAUDACAO`, { nome }) }}
          </label>
          <textarea
            :id="`${base}-saudacao`"
            v-model="saudacao"
            data-saudacao
            rows="2"
            :maxlength="MAX_SAUDACAO"
            :placeholder="sugestao()"
            :aria-describedby="`${base}-saudacao-dica`"
            class="w-full px-3 py-2.5 text-base rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 border-0 !mb-0 text-n-slate-12 resize-none"
          />
          <p :id="`${base}-saudacao-dica`" class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.SAUDACAO_DICA`, { nome }) }}
          </p>
        </section>

        <section
          data-voz
          class="flex items-center gap-3 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
        >
          <span
            class="grid rounded-full place-items-center size-10 shrink-0 bg-n-teal-3"
            aria-hidden="true"
          >
            <span class="i-lucide-audio-lines size-5 text-n-teal-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <p class="m-0 text-sm font-semibold text-n-slate-12">
              {{ t(`${NS}.${voz || 'VOZ_A_ESCOLHER'}`) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(`${NS}.${voz ? 'VOZ_TEXTO' : 'VOZ_A_ESCOLHER_TEXTO'}`, {
                  nome,
                })
              }}
            </p>
          </div>
        </section>

        <div class="flex flex-col gap-1 p-3 text-sm rounded-xl bg-n-blue-2">
          <p class="m-0 text-n-slate-12">{{ t(`${NS}.PASSAR`, { nome }) }}</p>
          <a
            v-if="podeEscolherQuemRecebe"
            data-quem-recebe
            :href="linkQuemRecebe"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1 font-medium underline min-h-11 w-fit text-n-blue-11"
          >
            {{ t(`${NS}.ESCOLHER_QUEM`) }}
            <span class="i-lucide-external-link size-4" aria-hidden="true" />
          </a>
        </div>

        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
          <span
            class="i-lucide-lock size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ t(`${NS}.PRIVACIDADE`) }}
        </p>
      </template>
    </div>

    <template #rodape>
      <AgenteErro
        v-if="falhou"
        data-erro
        :titulo="tituloDoErro"
        :garantia="t(`${NS}.ERRO_GARANTIA`)"
        :acao="t(`${NS}.TENTAR`)"
        :carregando="salvando"
        @acao="salvar"
      />
      <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
        <AgenteBotao
          variante="contorno"
          tamanho="lg"
          class="max-sm:w-full"
          :desabilitado="salvando"
          @click="emit('fechar')"
        >
          {{ t(`${NS}.CANCELAR`) }}
        </AgenteBotao>
        <AgenteBotao
          v-if="!falhou"
          data-salvar
          tamanho="lg"
          class="max-sm:w-full"
          :icone="vaiParaAChave ? 'i-lucide-key-round' : ''"
          :carregando="salvando"
          :rotulo-carregando="t(`${NS}.SALVANDO`)"
          @click="salvar"
        >
          {{ rotuloSalvar }}
        </AgenteBotao>
      </div>
    </template>
  </AgenteGaveta>
</template>
