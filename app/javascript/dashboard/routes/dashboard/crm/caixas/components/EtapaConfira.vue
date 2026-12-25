<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import AgenteIa from './AgenteIa.vue';
import { useAgenteIaPorCaixa } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useAgenteIaPorCaixa';
import FunilSelo from './FunilSelo.vue';
import {
  assuntosDe,
  comQuemFica,
  corDoFunil,
  funisDaCaixa,
  juntar,
  mudancas,
  portaOuRobo,
  primeiroNome,
  quemCuida,
  quemFazTriagem,
  roboExterno,
  umFunilSo,
} from '../helpers/caixa';
import {
  agentesDoFormulario,
  areaQueAtende,
  donoDoFunil,
  ficaNaCaixa,
  funisDoAgente,
  funisSemAgente,
  mudancasDosAgentes,
  nomesDosFunis,
} from '../helpers/agentesIa';
import { chaveDoModo, useIaDeAssunto } from '../helpers/iaDeAssunto';

// #1149 — etapa 4: a caixa inteira em frases antes do Salvar, com o que muda
// em relação ao que está salvo hoje.
const props = defineProps({
  form: { type: Object, required: true },
  original: { type: Object, required: true },
  funis: { type: Array, required: true },
  // #1140 — { triagem, funis } do servidor; null enquanto confere.
  quemRecebe: { type: Object, default: null },
  quemRecebeErro: { type: Boolean, default: false },
  // #4255 — a pessoa pode mudar quando a equipe é chamada.
  podeAlterarPassagem: { type: Boolean, default: false },
});

defineEmits(['conferirDeNovo', 'alterarPassagem']);

const { t, locale } = useI18n();
// #1648 — com a aba "Agente de IA" por caixa, o agente de outro sistema é um agente de IA como os nossos.
const porCaixa = useAgenteIaPorCaixa();
// #1676 — o resumo do modo segue o texto da etapa 3 (1 funil com a IA de assunto).
const iaDeAssunto = useIaDeAssunto();
const resumoDoModo = modo =>
  t(
    `CRM_CAIXAS.MODO_RESUMO.${chaveDoModo(modo, umFunilSo(props.form, props.funis), iaDeAssunto.value)}`
  );

const funisMarcados = computed(() => funisDaCaixa(props.form, props.funis));
const varios = computed(() => funisMarcados.value.length > 1);
const nomes = pessoas => juntar(pessoas.map(primeiroNome), locale.value);

// #1140 (decisão 7) — antes de salvar: as conversas em aberto de cada funil que
// sai (contagem do servidor) e, ficando um funil só, quem cuida dele passa a
// cuidar também das conversas sem assunto (é o que o servidor grava).
const avisos = computed(() => {
  const abertas = props.original.conversas_abertas || {};
  const saem = props.original.pipeline_ids.filter(
    id => !props.form.pipeline_ids.includes(id)
  );
  const frases = saem
    .filter(id => abertas[String(id)] > 0)
    .map(id =>
      t(
        'CRM_CAIXAS.MUDA.ABERTAS',
        {
          n: abertas[String(id)],
          funil: props.funis.find(funil => funil.id === id)?.name || '',
        },
        abertas[String(id)]
      )
    );
  if (
    props.original.pipeline_ids.length > 1 &&
    funisMarcados.value.length === 1
  ) {
    frases.push(
      t('CRM_CAIXAS.MUDA.UM_FUNIL', { funil: funisMarcados.value[0].name })
    );
  }
  return frases;
});

const pessoas = computed(() =>
  [...props.form.people]
    .sort(
      (a, b) =>
        Number(a.administrator) - Number(b.administrator) ||
        a.name.localeCompare(b.name)
    )
    .map(pessoa => {
      if (pessoa.administrator) {
        return { pessoa, texto: t('CRM_CAIXAS.CONFIRA.ADMIN') };
      }
      const assuntos = assuntosDe(
        pessoa,
        funisMarcados.value,
        t('CRM_CAIXAS.CONFIRA.SEM_ASSUNTO')
      );
      if (!assuntos.length) {
        return { pessoa, texto: t('CRM_CAIXAS.CONFIRA.NADA') };
      }
      const chave = pessoa.only_own ? 'SO_SUAS' : 'TODAS';
      return {
        pessoa,
        texto: t(`CRM_CAIXAS.CONFIRA.${chave}`, {
          assuntos: juntar(assuntos, locale.value),
        }),
      };
    })
);

// #1447 — com a Fase 2 dos Agentes: a porta, cada agente de área que fica na
// caixa e os funis que ficam com a porta. Sem ela, só a frase do robô.
const comAgentes = computed(() => Boolean(props.form.ai_agents));
const porta = computed(() =>
  comAgentes.value
    ? portaOuRobo(props.form.ai_agents.porta, props.form.agent_bot)
    : null
);
const areas = computed(() =>
  agentesDoFormulario(props.form).filter(agente =>
    ficaNaCaixa(agente, props.form.pipeline_ids)
  )
);
const textoDaArea = agente => {
  const meus = funisDoAgente(agente, funisMarcados.value);
  return meus.length
    ? t(
        'CRM_CAIXAS.CONFIRA.AGENTE_CUIDA',
        { funis: nomesDosFunis(meus, locale.value) },
        meus.length
      )
    : t('CRM_CAIXAS.PESSOAS.AGENTE_NADA');
};
const agentes = computed(() => [
  ...(porta.value
    ? [
        {
          id: `porta-${porta.value.id}`,
          nome: porta.value.name,
          texto: t('CRM_CAIXAS.PESSOAS.PORTA'),
        },
      ]
    : []),
  ...areas.value.map(agente => ({
    id: agente.id,
    nome: agente.name,
    texto: textoDaArea(agente),
  })),
]);
const comAPorta = computed(() => {
  if (!porta.value) return '';
  const sobra = funisSemAgente(areas.value, funisMarcados.value);
  return sobra.length
    ? t('CRM_CAIXAS.CONFIRA.FICA_COM_A_PORTA', {
        funis: nomesDosFunis(sobra, locale.value),
        porta: porta.value.name,
      })
    : '';
});

// #1140 — quem recebe é a resposta do servidor (regra do motor de entrega). A
// tela só junta os nomes e diz quem marcou o assunto mas fica de fora por ver
// só as dele.
const recebem = chave => {
  const ids =
    (chave === 'triagem'
      ? props.quemRecebe?.triagem
      : props.quemRecebe?.funis?.[String(chave)]) || [];
  return ids
    .map(id => props.form.people.find(pessoa => pessoa.id === id))
    .filter(Boolean);
};
const linhaDoRodizio = (chave, marcadas) => {
  const daFila = recebem(chave);
  const foraDaFila = marcadas.filter(
    pessoa => pessoa.only_own && !daFila.some(item => item.id === pessoa.id)
  );
  return {
    chave,
    quem: nomes(daFila),
    ou: juntar(daFila.map(primeiroNome), locale.value, 'disjunction'),
    quantas: daFila.length,
    fora: foraDaFila.map(pessoa =>
      t('CRM_CAIXAS.CONFIRA.SO_AS_DELE', { nome: primeiroNome(pessoa) })
    ),
  };
};

const rodizio = computed(() => [
  ...(varios.value
    ? [
        {
          ...linhaDoRodizio('triagem', quemFazTriagem(props.form)),
          nome: t('CRM_CAIXAS.CONFIRA.SEM_ASSUNTO_TITULO'),
          cor: 'bg-n-slate-8',
          fica: comQuemFica({
            quemRecebe: props.quemRecebe,
            chave: 'triagem',
            form: props.form,
          }),
        },
      ]
    : []),
  // #1447: com agente de área, ele atende primeiro e fica fora do rodízio; as
  // pessoas recebem quando o cliente pede uma pessoa.
  ...funisMarcados.value.map(funil => {
    const agente = donoDoFunil(areas.value, funil.id)?.name || '';
    return {
      ...linhaDoRodizio(funil.id, quemCuida(props.form, funil.id)),
      nome: funil.name,
      cor: corDoFunil(props.funis, funil.id),
      agente,
      funilId: funil.id,
      fica: comQuemFica({
        quemRecebe: props.quemRecebe,
        chave: funil.id,
        form: props.form,
        daArea: areaQueAtende(props.form, funil),
      }),
    };
  }),
]);
// #4255 — só promete alguém da equipe onde alguém é chamado.
const algumFica = computed(() => rodizio.value.some(item => item.fica));
const alguemRecebe = computed(() => rodizio.value.some(item => !item.fica));
const fraseDoRobo = computed(() => {
  const nome = props.form.agent_bot?.name;
  if (roboExterno(props.form.agent_bot) && !porCaixa.value)
    return t('CRM_CAIXAS.CONFIRA.ROBO_EXTERNO', { nome });
  // Sem a resposta do servidor, só o que é certo.
  const semPromessa = !props.quemRecebe || algumFica.value;
  return t(`CRM_CAIXAS.CONFIRA.${semPromessa ? 'ROBO_SO' : 'ROBO'}`, { nome });
});

const ninguemRecebe = computed(() => {
  if (!props.quemRecebe) return '';
  // Assunto com agente de área: ele assume a conversa, e a linha dele já diz
  // quando não há pessoa para quem o cliente pedir.
  const vazios = rodizio.value.filter(
    item => !item.quantas && !item.agente && !item.fica
  );
  return vazios.length
    ? t('CRM_CAIXAS.CONFIRA.NINGUEM_RECEBE', {
        assuntos: juntar(
          vazios.map(item => item.nome),
          locale.value
        ),
      })
    : '';
});

const lista = computed(() =>
  [
    ...mudancas(props.original, props.form, props.funis, {
      semAssunto: t('CRM_CAIXAS.CONFIRA.SEM_ASSUNTO'),
      locale: locale.value,
      iaDeAssunto: iaDeAssunto.value,
    }),
    ...mudancasDosAgentes(
      props.original,
      props.form,
      props.funis,
      locale.value
    ),
  ].map(({ chave, valores }) =>
    t(`CRM_CAIXAS.MUDA.${chave}`, {
      ...valores,
      resumo: valores.modo ? resumoDoModo(valores.modo) : '',
    })
  )
);
</script>

<template>
  <div class="flex flex-col gap-4 md:gap-6">
    <section
      v-if="!funisMarcados.length"
      class="rounded-2xl border border-n-amber-7 bg-n-amber-2 p-4 md:p-6 text-base text-n-slate-12"
    >
      {{ $t('CRM_CAIXAS.CONFIRA.SAI_DO_CRM') }}
    </section>

    <template v-else>
      <section
        class="flex flex-col gap-3 rounded-2xl border border-n-weak bg-n-solid-1 p-4 md:p-6"
      >
        <h3 class="mb-0 text-base font-semibold text-n-slate-12">
          {{ $t('CRM_CAIXAS.ETAPAS.CHEGA') }}
        </h3>
        <div class="flex flex-wrap gap-2">
          <FunilSelo
            v-for="funil in funisMarcados"
            :key="funil.id"
            :nome="funil.name"
            :cor="corDoFunil(funis, funil.id)"
          />
        </div>
        <p class="mb-0 text-[0.9375rem] text-n-slate-11">
          {{ resumoDoModo(form.modo) }}
        </p>
      </section>

      <section
        v-if="agentes.length"
        data-confira-agentes
        class="flex flex-col gap-3 rounded-2xl border border-n-weak bg-n-solid-1 p-4 md:p-6"
      >
        <h3 class="mb-0 text-base font-semibold text-n-slate-12">
          {{ $t('CRM_CAIXAS.PESSOAS.AGENTES_TITULO') }}
        </h3>
        <ul class="m-0 flex list-none flex-col gap-3 p-0">
          <li v-for="agente in agentes" :key="agente.id" class="flex">
            <AgenteIa :nome="agente.nome" :texto="agente.texto" />
          </li>
        </ul>
        <p
          v-if="comAPorta"
          class="mb-0 flex items-start gap-2 text-[0.9375rem] text-n-slate-11"
        >
          <span
            class="i-lucide-info mt-0.5 size-4 shrink-0"
            aria-hidden="true"
          />
          {{ comAPorta }}
        </p>
      </section>

      <section
        class="flex flex-col gap-3 rounded-2xl border border-n-weak bg-n-solid-1 p-4 md:p-6"
      >
        <h3 class="mb-0 text-base font-semibold text-n-slate-12">
          {{ $t('CRM_CAIXAS.CONFIRA.QUEM_VE') }}
        </h3>
        <ul class="m-0 flex list-none flex-col gap-3 p-0">
          <li
            v-for="linha in pessoas"
            :key="linha.pessoa.id"
            class="flex items-start gap-3"
          >
            <Avatar :name="linha.pessoa.name" :size="28" rounded-full />
            <p class="mb-0 pt-0.5 text-[0.9375rem] text-n-slate-12">
              <strong class="font-semibold">{{ linha.pessoa.name }}</strong>
              {{ linha.texto }}
            </p>
          </li>
        </ul>
      </section>

      <section
        class="flex flex-col gap-3 rounded-2xl border border-n-weak bg-n-solid-1 p-4 md:p-6"
      >
        <h3 class="mb-0 text-base font-semibold text-n-slate-12">
          {{ $t('CRM_CAIXAS.CONFIRA.RODIZIO') }}
        </h3>
        <p
          v-if="quemRecebe && alguemRecebe"
          data-rodizio-apoio
          class="-mt-1 mb-0 text-sm text-n-slate-11"
        >
          {{ $t('CRM_CAIXAS.CONFIRA.RODIZIO_APOIO') }}
        </p>
        <p
          v-if="form.agent_bot && !porta && alguemRecebe"
          data-robo
          class="mb-0 flex items-start gap-2 text-[0.9375rem] text-n-slate-12"
        >
          <span class="i-lucide-bot mt-1 size-4 shrink-0" aria-hidden="true" />
          {{ fraseDoRobo }}
        </p>
        <div
          v-if="quemRecebeErro"
          role="alert"
          class="flex flex-wrap items-center gap-3 text-[0.9375rem] text-n-ruby-11"
        >
          <span class="min-w-0 flex-1">
            {{ $t('CRM_CAIXAS.CONFIRA.ERRO_QUEM_RECEBE') }}
          </span>
          <Button
            :label="$t('CRM_CAIXAS.LISTA.TENTAR_DE_NOVO')"
            icon="i-lucide-refresh-cw"
            slate
            faded
            class="!min-h-11"
            @click="$emit('conferirDeNovo')"
          />
        </div>
        <p
          v-else-if="!quemRecebe"
          role="status"
          aria-busy="true"
          class="mb-0 text-[0.9375rem] text-n-slate-11"
        >
          {{ $t('CRM_CAIXAS.CONFIRA.CONFERINDO') }}
        </p>
        <p
          v-if="ninguemRecebe"
          data-ninguem-recebe
          class="mb-0 flex items-start gap-2 rounded-xl border border-n-amber-7 bg-n-amber-2 p-3 text-[0.9375rem] text-n-slate-12"
        >
          <span
            class="i-lucide-triangle-alert mt-0.5 size-4 shrink-0 text-n-amber-11"
            aria-hidden="true"
          />
          {{ ninguemRecebe }}
        </p>
        <ul v-if="quemRecebe" class="m-0 flex list-none flex-col gap-2 p-0">
          <li
            v-for="item in rodizio"
            :key="item.chave"
            class="flex flex-wrap items-center gap-x-2 text-[0.9375rem] text-n-slate-12"
          >
            <span
              class="size-2.5 rounded-full"
              :class="item.cor"
              aria-hidden="true"
            />
            <strong class="font-semibold">
              {{ $t('CRM_CAIXAS.CONFIRA.RODIZIO_NOME', { nome: item.nome }) }}
            </strong>
            <span
              v-if="item.fica"
              data-rodizio-fica
              class="flex basis-full items-start gap-2 ps-4"
            >
              <span
                class="i-lucide-bot mt-1 size-4 shrink-0 text-n-iris-11"
                aria-hidden="true"
              />
              <span class="flex min-w-0 flex-wrap items-center gap-x-3">
                <span>
                  {{
                    $t(
                      `CRM_CAIXAS.CONFIRA.${item.funilId ? 'FICA' : 'FICA_SEM_CARD'}`,
                      { nome: item.fica }
                    )
                  }}
                </span>
                <Button
                  v-if="item.funilId && podeAlterarPassagem"
                  link
                  :label="$t('CRM_CAIXAS.CONFIRA.ALTERAR')"
                  :aria-label="
                    $t('CRM_CAIXAS.CONFIRA.ALTERAR_ROTULO', {
                      funil: item.nome,
                    })
                  "
                  class="-my-2 !min-h-11"
                  @click="$emit('alterarPassagem', item.funilId)"
                />
              </span>
            </span>
            <span
              v-else-if="!item.agente"
              :class="item.quem ? '' : 'text-n-ruby-11'"
            >
              {{ item.quem || $t('CRM_CAIXAS.CONFIRA.NINGUEM') }}
            </span>
            <span
              v-else
              data-rodizio-agente
              class="flex basis-full flex-col gap-1 ps-4"
            >
              <span class="flex items-start gap-2">
                <span
                  class="i-lucide-bot mt-0.5 size-4 shrink-0 text-n-iris-11"
                  aria-hidden="true"
                />
                {{
                  $t('CRM_CAIXAS.CONFIRA.RODIZIO_AGENTE', { nome: item.agente })
                }}
              </span>
              <span
                class="flex items-start gap-2"
                :class="item.quantas ? '' : 'text-n-ruby-11'"
              >
                <span
                  class="i-lucide-users mt-0.5 size-4 shrink-0 text-n-slate-11"
                  aria-hidden="true"
                />
                {{
                  item.quantas
                    ? $t(
                        'CRM_CAIXAS.CONFIRA.RODIZIO_PESSOAS',
                        { nomes: item.ou },
                        item.quantas
                      )
                    : $t('CRM_CAIXAS.CONFIRA.RODIZIO_SEM_PESSOA')
                }}
              </span>
            </span>
            <span
              v-for="frase in item.fica ? [] : item.fora"
              :key="frase"
              data-rodizio-fora
              class="flex basis-full items-start gap-2 ps-4 text-sm text-n-slate-11"
            >
              <span
                class="i-lucide-eye-off mt-0.5 size-4 shrink-0"
                aria-hidden="true"
              />
              {{ frase }}
            </span>
          </li>
        </ul>
      </section>
    </template>

    <section
      v-if="avisos.length"
      data-aviso-antes-de-salvar
      class="flex flex-col gap-2 rounded-2xl border border-n-amber-7 bg-n-amber-2 p-4 md:p-6"
    >
      <p
        v-for="(frase, indice) in avisos"
        :key="indice"
        class="mb-0 flex items-start gap-2 text-[0.9375rem] text-n-slate-12"
      >
        <span
          class="i-lucide-triangle-alert mt-0.5 size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        {{ frase }}
      </p>
    </section>

    <section
      class="flex flex-col gap-3 rounded-2xl border border-n-blue-7 bg-n-blue-2 p-4 md:p-6"
    >
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ $t('CRM_CAIXAS.CONFIRA.MUDA') }}
      </h3>
      <ul v-if="lista.length" class="m-0 flex list-none flex-col gap-2 p-0">
        <li
          v-for="frase in lista"
          :key="frase"
          class="flex items-start gap-2 text-[0.9375rem] text-n-slate-12"
        >
          <span
            class="i-lucide-arrow-right mt-1 size-4 shrink-0 text-n-blue-11"
            aria-hidden="true"
          />
          {{ frase }}
        </li>
      </ul>
      <p v-else class="mb-0 text-[0.9375rem] text-n-slate-11">
        {{ $t('CRM_CAIXAS.CONFIRA.NADA_MUDOU') }}
      </p>
    </section>
  </div>
</template>
