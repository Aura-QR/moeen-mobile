import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:moean/core/network/remote/api_service.dart';
import 'package:moean/features/profile/presentation/cubit/change_password_state.dart';

class ChangePasswordCubit extends Cubit<ChangePasswordState> {
  ChangePasswordCubit() : super(ChangePasswordInitial());

  static ChangePasswordCubit get(BuildContext context) => BlocProvider.of(context);

  Future<void> changePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    if (!isClosed) emit(ChangePasswordLoading());

    final result = await ApiService.changePassword(
      currentPassword: currentPassword,
      password: password,
      passwordConfirmation: passwordConfirmation,
    );
    if (isClosed) return;

    result.fold(
      (error) {
        if (!isClosed) emit(ChangePasswordFailure(error));
      },
      (success) {
        if (!isClosed) emit(ChangePasswordSuccess());
      },
    );
  }
}
