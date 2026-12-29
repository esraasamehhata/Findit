using Microsoft.Data.SqlClient;
using System.Net;
using System.Net.Mail;
using Findit.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace Findit.Pages.Account;

public class ForgotPasswordModel : PageModel
{
    private readonly DB _db;
    private readonly IConfiguration _config;
    private readonly IWebHostEnvironment _env;
    private readonly ILogger<ForgotPasswordModel> _logger;

    public ForgotPasswordModel(DB db, IConfiguration config, IWebHostEnvironment env, ILogger<ForgotPasswordModel> logger)
    {
        _db = db;
        _config = config;
        _env = env;
        _logger = logger;
    }

    [BindProperty] public string Email { get; set; } = "";
    [BindProperty] public string VerificationCode { get; set; } = "";
    [BindProperty] public bool CodeSent { get; set; }
    public string? Message { get; set; }

    public IActionResult OnPostSendCode()
    {
        if (string.IsNullOrWhiteSpace(Email))
        {
            Message = "Please enter your email.";
            return Page();
        }

        var count = Convert.ToInt32(_db.ExecuteScalar(
            "SELECT COUNT(*) FROM users WHERE email = @email",
            new SqlParameter("@email", Email.Trim())));

        if (count == 0)
        {
            Message = "No account found with this email.";
            return Page();
        }

        string code = Random.Shared.Next(100000, 999999).ToString();

        string sentMessage = "A verification code has been sent to your email.";
        bool emailReady = !string.IsNullOrWhiteSpace(_config["Email:Address"])
                       && !string.IsNullOrWhiteSpace(_config["Email:AppPassword"]);

        if (!emailReady && _env.IsDevelopment())
        {
            // Testing on the developer's computer without a Gmail account:
            // the code is written in the console window only, never on the page.
            _logger.LogWarning("Forgot Password code for {Email}: {Code}", Email.Trim(), code);
            sentMessage = "Email is not set up on this computer. The code is in the application's console window.";
        }
        else
        {
            // Send the code by email first. If sending fails, nothing is saved.
            try
            {
                SendEmail(Email.Trim(), code);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Forgot Password email was not sent.");
                Message = "We could not send the email. Please try again later.";
                return Page();
            }
        }

        HttpContext.Session.SetString("ResetEmail", Email.Trim());
        HttpContext.Session.SetString("ResetCode", code);
        HttpContext.Session.Remove("ResetVerified"); // a new code must be verified again

        CodeSent = true;
        Message = sentMessage;
        return Page();
    }

    public IActionResult OnPostVerifyCode()
    {
        CodeSent = true;
        var savedCode = HttpContext.Session.GetString("ResetCode");
        if (string.IsNullOrEmpty(savedCode) || string.IsNullOrWhiteSpace(VerificationCode) || VerificationCode.Trim() != savedCode)
        {
            Message = "Invalid verification code.";
            return Page();
        }

        HttpContext.Session.SetString("ResetVerified", "true");
        return RedirectToPage("/Account/EnterNewPassword");
    }

    private void SendEmail(string toAddress, string code)
    {
        string sender = _config["Email:Address"]!;
        string appPassword = _config["Email:AppPassword"]!.Replace(" ", "");   // Google shows it in groups of 4

        using var smtp = new SmtpClient("smtp.gmail.com", 587)
        {
            EnableSsl = true,
            Credentials = new NetworkCredential(sender, appPassword)
        };

        var mail = new MailMessage(sender, toAddress)
        {
            Subject = "FindIt - Your verification code",
            Body = $"Your FindIt verification code is: {code}"
        };
        smtp.Send(mail);
    }
}
