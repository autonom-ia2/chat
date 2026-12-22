<script setup>
import { computed } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import MensagemFinal from './MensagemFinal.vue';
import { SO_SEGUIDOR, temLinkNoTexto } from './caminhoDoPrivado';
import { nomeDoAutor } from './redes';
import { NOMES } from './quemResponde';

// #3489: a confirmação do "Chamar no privado", numa voz só: quem comentou e o quê, como a mensagem chega (com a cara de uma
// conversa do Instagram), o que aparece no comentário e que depois de mandado não dá para apagar. Tudo vem do Painel
// (`data`) e do comentário (`item`), sem pedir nada ao servidor. No "só para quem me segue", a primeira mensagem é o convite
// com o botão; a mensagem vem depois que a pessoa segue. O Painel não traz foto da Página: sem ela, só o nome da caixa.
// #4039: com `pessoas`, é a de "Mandar para as N pessoas": o número no lugar de quem comentou, e a mesma mensagem. Para quem pediu o
// material, avisa quando a mensagem vai sem arquivo e sem link: ainda dá para mandar, porque o material pode ser o próprio texto.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
  // O comentário que vai receber o privado; com `pessoas`, o de uma delas (a rede e a caixa são as mesmas).
  item: { type: Object, required: true },
  // Quantas pessoas recebem, no envio para todas.
  pessoas: { type: Number, default: 0 },
  // Esperam o que o post prometeu.
  pediuOMaterial: { type: Boolean, default: false },
});

const emit = defineEmits(['material']);

const KEY = 'META_ADS_COMMENTS_AI.ON.SEND_PRIVATE.DIALOG';
const seguidor = computed(() => props.data.delivery === SO_SEGUIDOR);
const nome = computed(() => nomeDoAutor(props.item));
const mensagem = computed(() =>
  seguidor.value ? props.data.path_texts?.opening : props.data.message
);
const botao = computed(() => {
  if (!seguidor.value) return props.data.button || null;
  const titulo = props.data.path_texts?.opening_button;
  return titulo ? { title: titulo } : null;
});
const arquivo = computed(() =>
  seguidor.value ? null : props.data.file || null
);
const frase = computed(() => props.data.phrases?.[0]);
const noComentario = computed(() => {
  if (props.pessoas) return 'ALL.IN_COMMENT';
  return props.data.writes || props.data.phrases.length > 1
    ? 'IN_COMMENT_MANY'
    : 'IN_COMMENT';
});
// No "só para quem me segue", o material vai na mensagem que vem depois do convite.
const semMaterial = computed(
  () =>
    props.pediuOMaterial &&
    !props.data.file &&
    !props.data.button &&
    !temLinkNoTexto(props.data.message || '')
);
// O nome da caixa da rede onde o comentário chegou (a Página que vai mandar).
const caixa = computed(
  () =>
    (props.data.responders || []).find(
      rede => rede.network === props.item.network
    )?.caixa
);
</script>

<template>
  <div data-ia-private-preview class="flex flex-col gap-4">
    <h3
      data-ia-private-title
      class="m-0 text-base font-medium leading-6 text-n-slate-12"
    >
      {{
        $t(
          `${KEY}.${pessoas ? 'ALL.' : ''}${arquivo ? 'TITLE_FILE' : 'TITLE'}`,
          { material: arquivo?.name, nome, count: pessoas },
          pessoas
        )
      }}
    </h3>
    <p
      v-if="!pessoas"
      data-ia-private-commented
      class="m-0 text-sm text-n-slate-11"
    >
      {{ $t(`${KEY}.COMMENTED`, { nome, comentario: item.text }) }}
    </p>
    <div v-if="mensagem" class="flex flex-col gap-2">
      <p class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t(`${KEY}.ARRIVES`) }}
      </p>
      <div
        data-ia-private-frame
        class="flex flex-col gap-2 rounded-2xl bg-n-alpha-1 p-3 ring-1 ring-inset ring-n-weak"
      >
        <div class="flex flex-col">
          <span
            v-if="caixa"
            class="text-sm font-semibold leading-5 text-n-slate-12"
          >
            {{ caixa }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ $t(`${KEY}.CHANNEL`, { rede: NOMES[item.network] }) }}
          </span>
        </div>
        <MensagemFinal
          :message="mensagem"
          :button="botao"
          :file="arquivo"
          direto
          cheio
        />
      </div>
      <p
        v-if="data.writes"
        data-ia-private-may-change
        class="m-0 text-sm text-n-slate-11"
      >
        {{ $t(`${KEY}.${pessoas ? 'ALL.' : ''}MAY_CHANGE`) }}
      </p>
    </div>
    <div
      v-if="semMaterial"
      data-ia-private-no-material
      class="flex flex-col items-start gap-3 rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6"
    >
      <p
        class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12"
      >
        <span
          class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.${seguidor ? 'NO_MATERIAL_FOLLOWERS' : 'NO_MATERIAL'}`) }}
      </p>
      <Button
        type="button"
        data-ia-private-add-material
        variant="outline"
        icon="i-lucide-paperclip"
        :label="$t(`${KEY}.ADD_MATERIAL`)"
        class="!min-h-11 w-full !rounded-xl !bg-n-solid-1 sm:w-auto"
        @click="emit('material')"
      />
    </div>
    <p
      v-if="frase"
      data-ia-private-phrase
      class="m-0 text-sm leading-5 text-n-slate-12"
    >
      {{ $t(`${KEY}.${noComentario}`, { frase }) }}
    </p>
    <p
      data-ia-private-no-undo
      class="m-0 text-sm"
      :class="pessoas ? 'font-medium text-n-slate-12' : 'text-n-slate-11'"
    >
      {{ $t(`${KEY}.NO_UNDO`) }}
    </p>
  </div>
</template>
